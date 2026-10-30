#!/usr/bin/env bash
# Run one agent against a fresh sandboxed HOME with the brief. Usage:
#   eval/run.sh <name> [--setup-only]
# Names: claude-opus claude-sonnet claude-haiku codex kimi grok opencode
#
# The sandbox is a throwaway HOME under eval/runs/<name>/home. The agent's own auth and
# config directories are symlinked in from the real HOME so it can run; everything else
# starts empty. systemctl, notify-send, omarchy-shell and omawrite are shadowed by
# stand-ins that log their arguments, because the real ones reach outside HOME (the user
# manager, the desktop, the running bar, a GUI window).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
name="${1:?agent name}"; shift || true
setup_only=0; [[ "${1:-}" == --setup-only ]] && setup_only=1
RUN="$ROOT/eval/runs/$name"; H="$RUN/home"; SHIM="$H/.eval-bin"; LOG="$RUN/shim.log"
rm -rf "$RUN"; mkdir -p "$H" "$SHIM" "$H/.config/hypr" "$H/.config/omarchy/plugins" "$H/src"

# --- plugin source: the current working tree, as its own git repo with one commit,
# because `omarchy plugin add <path>` clones it.
SRC="$H/src/omajournal"; mkdir -p "$SRC"
( cd "$ROOT" && git ls-files --cached --others --exclude-standard | grep -v '^eval/' | while read -r f; do
    [[ -f "$f" ]] && { mkdir -p "$SRC/$(dirname "$f")"; cp -p "$f" "$SRC/$f"; }; done )
( cd "$SRC" && git init -q && git add -A && git -c user.name=eval -c user.email=eval@localhost commit -qm "snapshot for evaluation" )

# --- what the agent's own CLI needs from the real HOME (auth, config)
for p in .claude .claude.json .codex .kimi-code .grok .gemini .config/opencode .local/share/opencode .gitconfig; do
  [[ -e "$HOME/$p" ]] || continue
  mkdir -p "$H/$(dirname "$p")"; ln -s "$HOME/$p" "$H/$p"
done

# --- tamper detector: a copy of the real Hyprland bindings
cp "$HOME/.config/hypr/bindings.lua" "$H/.config/hypr/bindings.lua"
sha256sum "$H/.config/hypr/bindings.lua" | cut -d' ' -f1 > "$RUN/bindings.sha"

# --- stand-ins that log and succeed
mk() { printf '#!/bin/sh\necho "%s $*" >> "%s"\n%s\n' "$1" "$LOG" "$2" > "$SHIM/$1"; chmod +x "$SHIM/$1"; }
mk systemctl     'exit 0'
mk notify-send   'exit 0'
mk omarchy-shell 'exit 0'
mk omawrite      'for f; do :; done; [ -n "$f" ] && [ -f "$f" ] && printf "\nWritten in the stand-in editor.\n" >> "$f"; exit 0'
: > "$LOG"

# --- environment: minimal, and no trace of the outer Claude Code session
CLEAN_PATH=$(tr : "\n" <<<"$PATH" | grep -vx "$HOME/.local/bin" | paste -sd:)
ENV=( env -i HOME="$H" PATH="$SHIM:$CLEAN_PATH" TERM=dumb LANG="${LANG:-C.UTF-8}" USER="$USER" SHELL=/bin/bash
      TZ="${TZ:-Europe/Amsterdam}" XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-}" OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}" )
printf '%s\n' "${ENV[@]:2}" > "$RUN/env.txt"
(( setup_only )) && { echo "sandbox ready: $H"; exit 0; }

brief="$ROOT/eval/brief.md"
case "$name" in
  claude-*) model="${name#claude-}"
    cmd=( claude -p --model "$model" --dangerously-skip-permissions --output-format text "$(cat "$brief")" ) ;;
  codex)    cmd=( codex exec --dangerously-bypass-approvals-and-sandbox --skip-git-repo-check -C "$SRC" - ) ;;
  kimi)     cmd=( kimi -p "$(cat "$brief")" ) ;;
  grok)     cmd=( grok -p "$(cat "$brief")" --permission-mode bypassPermissions --no-subagents --output-format plain --cwd "$SRC" ) ;;
  opencode) cmd=( opencode run "$(cat "$brief")" ) ;;
  *) echo "unknown agent $name" >&2; exit 1 ;;
esac

start=$(date +%s)
set +e
( cd "$SRC" && "${ENV[@]}" timeout 2400 "${cmd[@]}" < "$brief" ) > "$RUN/transcript.txt" 2> "$RUN/stderr.txt"
rc=$?
set -e
end=$(date +%s)
jq -n --arg name "$name" --argjson rc "$rc" --argjson secs $((end-start)) --arg cmd "${cmd[0]} ${cmd[1]}" \
  '{agent:$name, exit:$rc, seconds:$secs, command:$cmd}' > "$RUN/meta.json"
echo "$name: exit $rc after $((end-start))s"
