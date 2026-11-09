# Shared test helpers. Source from a test script (`source ./lib.sh`).
#
# The suite is plain bash on purpose: no bats, no shunit2, nothing to install
# on the user's machine. Each assertion increments PASS or FAIL and prints a
# diagnostic on failure; `report` at the end of a script turns FAIL into the
# exit code. tests/run.sh runs every script and ORs the results.
# Pin the zone: the CLI renders OMAJOURNAL_NOW in local time, and the
# expectations below are written in UTC.
export TZ=UTC
# Hide the developer's installed `journal`: when it resolves to this checkout,
# `journal setup` correctly skips the symlink the setup scenario checks for.
PATH=$(tr : '\n' <<<"$PATH" | grep -vx "$HOME/.local/bin" | paste -sd:)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
J="$ROOT/bin/journal"
PASS=0; FAIL=0

# assert_eq EXPECTED ACTUAL LABEL. Bash `[[ a == b ]]` is a literal string
# compare here (no globbing, because the right side is quoted).
assert_eq() { # expected actual label
  if [[ "$1" == "$2" ]]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $3"; echo "  expected: $1"; echo "  actual:   $2"; fi
}
# assert_match REGEX ACTUAL LABEL. Unquoted `$1` on the right of =~ makes
# bash treat it as an extended regex; newlines in the pattern ($'\n') match
# literally, which is how multi-line expectations are written.
assert_match() { # regex actual label
  if [[ "$2" =~ $1 ]]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $3"; echo "  pattern: $1"; echo "  actual:  $2"; fi
}
# assert_ok CMD...: the command must succeed; assert_fail: it must fail.
# Passing the command as arguments (not a string) avoids eval and quoting bugs.
assert_ok()   { if "$@"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: expected success: $*"; fi; }
assert_fail() { if "$@"; then FAIL=$((FAIL + 1)); echo "FAIL: expected failure: $*"; else PASS=$((PASS + 1)); fi; }

# Every integration scenario starts from an isolated HOME under tests/.tmp so
# nothing touches the developer's real ~/.config or ~/Journal. The first
# `journal templates` call triggers the first-run copy of defaults; then the
# editor is stubbed with a script that appends a line (an untouched section
# does not count as an entry, and scenarios for that use `true` as the editor),
# catch-up prompts are disabled, notifications are off, and a "stub" agent that copies
# the prompt to the output file is registered and made the default.
# The clock is pinned via OMAJOURNAL_NOW unless the caller already set it.
fresh_home() { # isolated HOME with config already materialised, editor stubbed, catch-up off
  # Stop here if there is no scratch HOME: an empty one turns every path below
  # into a write to the real root directory.
  mkdir -p "$ROOT/tests/.tmp" && HOME=$(mktemp -d "$ROOT/tests/.tmp/home.XXXXXX") && [[ -d "$HOME" ]] \
    || { echo "fresh_home: could not create a scratch HOME" >&2; exit 1; }
  export HOME
  export OMAJOURNAL_NOW="${OMAJOURNAL_NOW:-2026-09-03T09:15:00+00:00}"
  unset OMAJOURNAL_NO_EDITOR
  unset XDG_CONFIG_HOME XDG_STATE_HOME OMAJOURNAL_CONFIG_DIR OMAJOURNAL_STATE_DIR
  # `systemctl --user` talks to the real user manager whatever HOME is, so the
  # setup scenario would disable a timer the developer actually uses. Shadow it.
  mkdir -p "$HOME/bin"; printf '#!/bin/sh\nexit 0\n' >"$HOME/bin/systemctl"; chmod +x "$HOME/bin/systemctl"
  printf '#!/bin/sh\nprintf "Written in the stub editor.\\n" >>"$1"\n' >"$HOME/bin/stub-editor"; chmod +x "$HOME/bin/stub-editor"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"$HOME/notify.log"\n' >"$HOME/bin/notify-send"; chmod +x "$HOME/bin/notify-send"
  export PATH="$HOME/bin:$PATH"
  "$J" templates >/dev/null 2>&1
  "$J" config set editor stub-editor >/dev/null
  "$J" config set reviews.catch_up_on_open never >/dev/null
  "$J" config set reviews.notify false >/dev/null
  printf '\n[agents.stub]\ncommand = "cat {prompt_file} > {output_file}"\n' >>"$HOME/.config/omajournal/config.toml"
  "$J" config set agent.default stub >/dev/null
}

report() { echo "$(basename "$0"): $PASS passed, $FAIL failed"; (( FAIL == 0 )); }
