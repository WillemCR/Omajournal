# Shared test helpers. Source from a test script.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
J="$ROOT/bin/journal"
PASS=0; FAIL=0

assert_eq() { # expected actual label
  if [[ "$1" == "$2" ]]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $3"; echo "  expected: $1"; echo "  actual:   $2"; fi
}
assert_match() { # regex actual label
  if [[ "$2" =~ $1 ]]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $3"; echo "  pattern: $1"; echo "  actual:  $2"; fi
}
assert_ok()   { if "$@"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: expected success: $*"; fi; }
assert_fail() { if "$@"; then FAIL=$((FAIL + 1)); echo "FAIL: expected failure: $*"; else PASS=$((PASS + 1)); fi; }

fresh_home() { # isolated HOME with config already materialised, editor stubbed, catch-up off
  export HOME; HOME=$(mktemp -d "$ROOT/tests/.tmp/home.XXXXXX")
  export OMAJOURNAL_NOW="${OMAJOURNAL_NOW:-2026-09-03T09:15:00+00:00}" OMAJOURNAL_NO_EDITOR=1
  unset XDG_CONFIG_HOME XDG_STATE_HOME OMAJOURNAL_CONFIG_DIR OMAJOURNAL_STATE_DIR
  "$J" templates >/dev/null 2>&1
  "$J" config set editor true >/dev/null
  "$J" config set reviews.catch_up_on_open never >/dev/null
  "$J" config set reviews.notify false >/dev/null
  printf '\n[agents.stub]\ncommand = "cat {prompt_file} > {output_file}"\n' >>"$HOME/.config/omajournal/config.toml"
  "$J" config set agent.default stub >/dev/null
}

report() { echo "$(basename "$0"): $PASS passed, $FAIL failed"; (( FAIL == 0 )); }
