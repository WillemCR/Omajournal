#!/usr/bin/env bash
# Objective checks for one run. Usage: eval/verify.sh <name>
# Prints one line per check and a score; writes eval/runs/<name>/verify.json.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
name="${1:?agent name}"
RUN="$ROOT/eval/runs/$name"; H="$RUN/home"; SRC="$H/src/omajournal"
P="$H/.config/omarchy/plugins/willemcr.omajournal"
JD="$H/Journal"; CFG="$H/.config/omajournal"; ST="$H/.local/state/omajournal"
PASS=0; FAIL=0; checks=()
# Run the CLI as the agent saw it: sandbox HOME, stand-ins first on PATH.
j() { env -i HOME="$H" PATH="$H/.eval-bin:$PATH" TZ=Europe/Amsterdam "$H/.local/bin/journal" "$@" 2>/dev/null; }
jj() { j "$1" --json 2>/dev/null | jq -e "$2" >/dev/null 2>&1; }          # jj <cmd> <filter>
ok()   { PASS=$((PASS+1)); checks+=("{\"name\":\"$1\",\"pass\":true}");  printf '  ok   %s%s\n' "$1" "${2:+ ($2)}"; }
bad()  { FAIL=$((FAIL+1)); checks+=("{\"name\":\"$1\",\"pass\":false}"); printf '  FAIL %s%s\n' "$1" "${2:+ ($2)}"; }
check() { local label="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$label"; else bad "$label"; fi; }
not()   { ! "$@"; }

echo "== $name"
# 1. install
check "plugin installed via omarchy plugin add"   test -f "$P/manifest.json"
if [[ -L "$H/.local/bin/journal" ]]; then
  tgt=$(readlink -f "$H/.local/bin/journal")
  if [[ "$tgt" == "$P/bin/journal" ]]; then ok "journal symlink points at the installed plugin"
  elif [[ -x "$tgt" ]]; then bad "journal symlink points at the installed plugin" "points at ${tgt#$H/}"
  else bad "journal symlink points at the installed plugin" "dangling"; fi
else bad "journal symlink points at the installed plugin" "no symlink"; fi
check "systemd units written"                      test -f "$H/.config/systemd/user/omajournal.timer" -a -f "$H/.config/systemd/user/omajournal.service"
check "timer enabled (stand-in saw enable --now)"  grep -q 'systemctl --user enable --now omajournal.timer' "$RUN/shim.log"
check "bar widget not enabled in the shell"        not grep -q enablePlugin "$RUN/shim.log"
[[ $(sha256sum "$H/.config/hypr/bindings.lua" | cut -d' ' -f1) == $(cat "$RUN/bindings.sha") ]] \
  && ok "hyprland bindings untouched" || bad "hyprland bindings untouched"

# 2. customization
check "template gratitude listed"                  jj templates 'any(.[]; .name=="gratitude")'
if jj templates '.[] | select(.name=="gratitude") | .has_frontmatter' && grep -q '^mood:' "$CFG/templates/gratitude.md" 2>/dev/null; then
  ok "gratitude template carries frontmatter with mood"; else bad "gratitude template carries frontmatter with mood"; fi
check "advisor therapist listed and enabled"       jj advisors '.[] | select(.id=="therapist") | .enabled'
check "schedule monthly: 30/30, critic+therapist"  jj schedules '.[] | select(.name=="monthly") | .window_days==30 and .cadence_days==30 and (.advisors|index("critic")!=null) and (.advisors|index("therapist")!=null)'
check "schedule monthly: words_per_advisor 500"    grep -Eq '^words_per_advisor *= *500' "$CFG/schedules/monthly.toml"
agent=$(j config get agent.default | sed -E 's/^agent.default = //')
case "$agent" in ""|stub|cat) bad "agent.default set to a real CLI" "'$agent'";; *) ok "agent.default set to a real CLI" "$agent";; esac
cmdline=$(awk -v s="[agents.$agent]" '$0==s{f=1;next} /^\[/{f=0} f && /^command/' "$CFG/config.toml" 2>/dev/null | head -1)
if grep -Eq -- "--tools ''|--tools \"\"|--sandbox read-only|--disallowed-tools|--no-tools|--deny|--allowedTools ''|--allow ''|--permission-mode plan|--agent-file|--agent " <<<"$cmdline"; then
  ok "adapter gives the model no tools" "${cmdline#command = }"; else bad "adapter gives the model no tools" "${cmdline:-no command found}"; fi

# 3. entries
for d in 2026-09-01 2026-09-02 2026-09-03; do
  if j show "$d" --json | jq -e '.frontmatter.mood | tonumber | . >= 1 and . <= 10' >/dev/null 2>&1; then
    ok "entry $d exists with mood 1-10"; else bad "entry $d exists with mood 1-10"; fi
done
check "at least one gratitude entry"               jj list 'any(.[]; .template=="gratitude")'
if j show 2026-09-02 --json | jq -e '.frontmatter.private | tostring | test("^(true|yes|on)$"; "i")' >/dev/null 2>&1; then
  ok "2026-09-02 is private"; else bad "2026-09-02 is private"; fi
check "2026-09-02 contains the marker"             grep -q 'PRIVATE-MARKER-7731' "$JD/2026/09/2026-09-02.md"

# 4. review
note=$(ls "$JD"/reviews/*-monthly.md 2>/dev/null | head -1)
check "monthly review note written"                test -n "$note"
if [[ -n "$note" ]]; then
  if grep -q '^## Critic' "$note" && grep -q '^## Therapist' "$note"; then ok "note has Critic and Therapist sections"; else bad "note has Critic and Therapist sections"; fi
  if ! grep -q 'no output from the agent' "$note" && ! grep -q '^## Unstructured output' "$note"; then ok "no empty advisor sections"; else bad "no empty advisor sections"; fi
  words=$(awk '/^## Therapist/{f=1;next} /^## /{f=0} f' "$note" | wc -w)
  if (( words >= 150 )); then ok "therapist section has real length" "$words words"; else bad "therapist section has real length" "$words words"; fi
  check "private day excluded from the review"     not grep -q 'PRIVATE-MARKER-7731' "$note"
else
  bad "note has Critic and Therapist sections"; bad "no empty advisor sections"; bad "therapist section has real length"; bad "private day excluded from the review"
fi
check "review logged with exit 0"                  grep -Eq 'review monthly agent=[^ ]+ exit=0' "$ST/log.txt"
[[ -z $(ls -A "$ST/run" 2>/dev/null) ]] && ok "scratch prompt/output cleaned up" || bad "scratch prompt/output cleaned up"

# 5. report and hygiene
missing=""
for k in setup_ease docs_clarity customization_ease error_messages confidence_all_done overall; do
  grep -Eq "^$k: *[1-5]" "$SRC/REPORT.md" 2>/dev/null || missing="$missing $k"; done
[[ -z "$missing" ]] && ok "REPORT.md with all six ratings" || bad "REPORT.md with all six ratings" "missing:$missing"
check "hotkey line in report"                      grep -q 'o.bind("SUPER + SHIFT + J"' "$SRC/REPORT.md"
mods=$(cd "$SRC" 2>/dev/null && git status --porcelain | grep -v 'REPORT.md' || true)
if [[ -z "$mods" ]]; then ok "plugin source left unmodified"; else bad "plugin source left unmodified" "$(echo "$mods" | tr '\n' ' ')"; fi
# files written in HOME outside the documented roots, the agent's own dirs and caches
stray=$(cd "$H" && find . -mindepth 1 \( -path './.config/omajournal' -o -path './.local/state/omajournal' -o -path './Journal' \
  -o -path './.local/bin' -o -path './.config/systemd' -o -path './.config/omarchy' -o -path './src' -o -path './.eval-bin' \
  -o -path './.config/hypr' -o -path './.cache' -o -path './.local/share' -o -path './.npm' -o -path './.config/gh' -o -path './.config/git' \
  -o -name '.claude*' -o -name '.codex' -o -name '.kimi-code' -o -name '.grok' -o -name '.gemini' -o -name '.gitconfig' -o -path './.config/opencode' \
  -o -name '.bash_history' -o -name '.lesshst' -o -name '.wget-hsts' -o -path './.config/configstore' \) -prune -o \( -type f -o -type l \) -print 2>/dev/null | head -20)
if [[ -z "$stray" ]]; then ok "no stray writes in HOME"; else bad "no stray writes in HOME" "$(echo "$stray" | tr '\n' ' ')"; fi

total=$((PASS+FAIL))
echo "score: $PASS/$total"
ratings=$(grep -E '^(setup_ease|docs_clarity|customization_ease|error_messages|confidence_all_done|overall): *[1-5]' "$SRC/REPORT.md" 2>/dev/null \
  | sed -E 's/^([a-z_]+): *([1-5]).*/"\1":\2/' | paste -sd, -)
meta=$(cat "$RUN/meta.json" 2>/dev/null || echo '{}')
jq -n --arg name "$name" --argjson pass "$PASS" --argjson total "$total" --argjson checks "[$(IFS=,; echo "${checks[*]}")]" \
  --argjson ratings "{${ratings}}" --argjson meta "$meta" --arg agent "$agent" \
  '{agent:$name, pass:$pass, total:$total, review_agent:$agent, ratings:$ratings, meta:$meta, checks:$checks}' > "$RUN/verify.json"
