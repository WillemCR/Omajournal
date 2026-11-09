#!/usr/bin/env bash
# Unit tests: source bin/journal and exercise pure functions.
#
# `source "$J"` loads every function without running main (see the last line
# of bin/journal). It also turns on `set -euo pipefail`, which would abort the
# test script on the first failing assertion; `set +e +u` switches that back
# off so every assertion runs and gets counted.
# These tests target the functions the spec names: heading parsing, coverage,
# window/cadence maths, the catch-up decision, private exclusion and prompt
# assembly. Each is a pure function taking arguments and printing a result,
# which is what makes them testable without a journal on disk.
cd "$(dirname "$0")" && source ./lib.sh
mkdir -p "$ROOT/tests/.tmp"
source "$J"; set +e +u

# --- heading parsing (@Name)
assert_eq $'08:12\tdaily\t' "$(parse_heading '## 08:12 daily')" "plain heading"
assert_eq $'17:40\tinteraction\tSanne' "$(parse_heading '## 17:40 interaction @Sanne')" "heading with @Name"
assert_eq $'17:40\tinteraction\tSanne de Vries' "$(parse_heading '## 17:40 interaction @Sanne de Vries  ')" "multi-word name, trailing space trimmed"
assert_fail parse_heading '### 08:12 daily'
assert_fail parse_heading '## morning daily'
assert_fail parse_heading 'Some text ## 08:12 daily'

# --- date maths
assert_eq 6 "$(days_between 2026-08-28 2026-09-03)" "days_between dates"
assert_eq 7 "$(days_between 2026-08-27T23:59:00+02:00 2026-09-03)" "days_between uses date part of timestamp"
assert_eq 2026-08-28 "$(date_add 2026-09-03 -6)" "date_add negative"
assert_eq 2026-03-01 "$(date_add 2026-02-28 1)" "date_add month roll"

# --- coverage
assert_eq 0.43 "$(coverage 3 7)" "coverage 3/7"
assert_eq 1.00 "$(coverage 7 7)" "coverage full"
assert_eq 0.00 "$(coverage 0 0)" "coverage zero window"
assert_ok below 0.29 0.30
assert_fail below 0.30 0.30

# --- window / cadence
assert_ok is_due "" 7 2026-09-03                              # never run -> due
assert_ok is_due 2026-08-27T09:00:00+00:00 7 2026-09-03       # exactly 7 days -> due
assert_fail is_due 2026-08-28T09:00:00+00:00 7 2026-09-03     # 6 days -> not due
assert_ok is_due 2026-09-01T09:00:00+00:00 2 2026-09-03       # checkin 5/2

# --- catch-up decision
assert_eq run    "$(catch_up_decision auto 1 0)"   "auto + due -> run"
assert_eq prompt "$(catch_up_decision prompt 1 1)" "prompt + due + tty -> prompt"
assert_eq notify "$(catch_up_decision prompt 1 0)" "prompt + due, no tty -> notify"
assert_eq skip   "$(catch_up_decision never 1 1)"  "never -> skip"
assert_eq skip   "$(catch_up_decision auto 0 1)"   "not due -> skip"

# --- frontmatter and private exclusion
tmp=$(mktemp "$ROOT/tests/.tmp/fm.XXXXXX")
printf -- '---\ndate: 2026-09-02\nmood: 6   # comment\nprivate: true\n---\n\n## 08:00 daily\nhi\n' >"$tmp"
assert_eq 6 "$(fm_get "$tmp" mood)" "fm_get strips comment"
assert_ok is_private "$tmp"
assert_eq '{"date":"2026-09-02","mood":6,"private":true}' "$(fm_json "$tmp" | jq -c .)" "fm_json types"
printf -- '---\ndate: 2026-09-02\nprivate: false\n---\n' >"$tmp"
assert_fail is_private "$tmp"
for v in yes On TRUE; do printf -- '---\nprivate: %s\n---\n' "$v" >"$tmp"; assert_ok is_private "$tmp"; done
for v in no 1 "" ; do printf -- '---\nprivate: %s\n---\n' "$v" >"$tmp"; assert_fail is_private "$tmp"; done
printf 'no frontmatter\n' >"$tmp"
assert_fail is_private "$tmp"

# --- TOML parsing
printf 'a = "x # not comment"  # comment\nn = 3 # c\n[s.t]\nlist = ["p", "q"]\nflag = true\n' >"$tmp"
assert_eq $'a\tx # not comment\nn\t3\ns.t.list\tp q\ns.t.flag\ttrue' "$(toml_parse "$tmp")" "toml_parse sections, arrays, comments"
printf '%s\n' 'q = "say \"hi\" \\ and '"'"'x'"'"'"  # c' >"$tmp"
assert_eq $'q\tsay "hi" \\ and \'x\'' "$(toml_parse "$tmp")" "toml_value decodes escaped quote and backslash"

# --- prompt assembly with word targets
# build_prompt reads advisor files from $CONFIG_DIR, so point CONFIG_DIR at a
# scratch directory with two advisors: one with frontmatter (name + words) and
# one bare prompt file, to cover both code paths in advisor_name/advisor_body.
export CONFIG_DIR="$ROOT/tests/.tmp/cfg.$$"; mkdir -p "$CONFIG_DIR/advisors"
printf -- '---\nname: Critic\nwords: 150\n---\nBe harsh.\n' >"$CONFIG_DIR/advisors/critic.md"
printf -- 'No frontmatter advisor body.\n' >"$CONFIG_DIR/advisors/plain.md"
e1d=$(mktemp -d "$ROOT/tests/.tmp/e.XXXXXX"); e1="$e1d/2026-09-01.md"; printf -- '---\ndate: 2026-09-01\nmood: 5\n---\n\n## 09:00 daily\nSlept badly.\n## 10:00 note\n# user h1 inside body\n' >"$e1"
out=$(mktemp "$ROOT/tests/.tmp/p.XXXXXX")
build_prompt "$out" weekly 2026-08-28 2026-09-03 auto "2026-08-28 2026-08-29" 1 "critic:150 plain:300" "$e1"
p=$(cat "$out")
assert_match 'Window: 2026-08-28 to 2026-09-03 \(7 days\)' "$p" "prompt window line"
assert_match 'Days with entries: 1\. Days without: 2\. Days withheld as private: 1\.' "$p" "prompt counts"
assert_match 'reply in the language the entries are written in' "$p" "auto language"
assert_match $'- 2026-08-28\n- 2026-08-29' "$p" "empty dates listed"
assert_match '### 2026-09-01 \(mood 5\)' "$p" "entry day heading with mood"
assert_match $'\n#### 09:00 daily\n' "$p" "entry headings demoted"
assert_match $'\n### user h1 inside body\n' "$p" "user h1 demoted"
assert_match $'## Critic\n\nTarget length: about 150 words\.\n\nBe harsh\.' "$p" "advisor section with word target"
assert_match $'## plain\n\nTarget length: about 300 words\.\n\nNo frontmatter advisor body\.' "$p" "advisor without frontmatter falls back to id"
assert_eq "Advisors Critic Entries plain" "$(grep -E '^## ' "$out" | sed 's/^## //' | grep -v 'Days without' | sort | tr '\n' ' ' | sed 's/ $//')" "only expected h2 headings"
build_prompt "$out" weekly 2026-09-03 2026-09-03 nl "" 0 "critic:150" "$e1"
assert_match 'reply in "nl"' "$(cat "$out")" "explicit language"

# --- untouched sections
mkdir -p "$CONFIG_DIR/templates"
printf -- '---\ndate: {{date}}\n---\n\nTakeaway:\n' >"$CONFIG_DIR/templates/daily.md"
printf 'With {{name}} at {{time}} on {{date}}:\n' >"$CONFIG_DIR/templates/talk.md"
assert_eq 'With R&D \ friends at 09:30 on 2026-09-05:' "$(render_template "$CONFIG_DIR/templates/talk.md" 2026-09-05 09:30 'R&D \ friends')" "template substitution preserves literal name characters"
d1="$e1d/2026-09-05.md"
printf -- '---\ndate: 2026-09-05\n---\n\n## 08:00 daily\n\nTakeaway:\n' >"$d1"
assert_eq "" "$(written_sections "$d1")" "template body alone is untouched"
assert_eq $'daily\t' "$(scan_sections "$d1" last)" "untouched final section reported"
assert_fail has_writing "$d1"
printf -- '---\ndate: 2026-09-05\n---\n\n## 08:00 daily\n\nTakeaway: fine\n\n## Ideas\n' >"$d1"
assert_ok has_writing "$d1"
assert_eq "" "$(scan_sections "$d1" last)" "written final section is not reusable"
assert_match '## Ideas' "$(written_sections "$d1")" "a free-form heading stays in the body"
printf -- '---\ndate: 2026-09-05\n---\n\n## 09:30 talk @R&D\nWith R&D at 09:30 on 2026-09-05:\n\n## 10:00 gone @X\n\n' >"$d1"
assert_fail has_writing "$d1"
assert_eq $'gone\tX' "$(scan_sections "$d1" last)" "placeholders filled, missing template with blank body is untouched"
printf -- '---\ndate: 2026-09-05\n---\n\n## 10:00 gone\nKept.\n' >"$d1"
assert_ok has_writing "$d1"
printf -- '---\ndate: 2026-09-05\n---\n' >"$d1"
assert_fail has_writing "$d1"
assert_fail has_writing "$e1d/2026-01-01.md"

# --- section extraction from agent output
printf '## Critic\nline one\n\n## Summary (200 words)\nsum\n# Trailing\nx\n' >"$tmp"
assert_eq $'line one\n' "$(extract_section "$tmp" Critic)"$'\n' "extract first section"
assert_eq 'sum' "$(extract_section "$tmp" summary)" "extract case-insensitive, trailing parenthetical ignored"
assert_fail extract_section "$tmp" Coach
printf '**Critic**\nharsh\n**Evidence:**\nquote\n**Summary:**\nsum\n' >"$tmp"
assert_eq $'harsh\n**Evidence:**\nquote' "$(extract_section "$tmp" Critic 'Critic|Summary')" "bold heading; bold label inside body is not a boundary"
assert_eq 'sum' "$(extract_section "$tmp" Summary 'Critic|Summary')" "bold heading with colon"
assert_fail extract_section "$tmp" Evidence 'Critic|Summary'   # bold label that is not an advisor is body text

# --- a failed trace or parser must never report a clean write audit
audit=$(mktemp -d "$ROOT/tests/.tmp/audit.XXXXXX")
mkdir -p "$audit/tests" "$audit/bin"
cp "$ROOT/tests/trace-writes.sh" "$audit/tests/"
printf '#!/bin/sh\nexit 42\n' >"$audit/bin/strace"; chmod +x "$audit/bin/strace"
assert_fail env PATH="$audit/bin:$PATH" bash "$audit/tests/trace-writes.sh" >/dev/null
printf '#!/bin/sh\nexit 0\n' >"$audit/bin/strace"
printf 'raise SystemExit(42)\n' >"$audit/tests/trace-writes.py"
assert_fail env PATH="$audit/bin:$PATH" bash "$audit/tests/trace-writes.sh" >/dev/null

cat >"$audit/split.log" <<'TRACE'
10 chdir("/outside") = 0
10 clone(child_stack=NULL, flags=SIGCHLD <unfinished ...>
10 <... clone resumed>) = 11
11 mkdir("child", 0777 <unfinished ...>
12 openat(AT_FDCWD, "/outside/failed", O_WRONLY|O_CREAT <unfinished ...>
11 <... mkdir resumed>) = 0
12 <... openat resumed>) = -1 EACCES (Permission denied)
TRACE
assert_eq /outside/child "$(python3 "$ROOT/tests/trace-writes.py" "$audit/split.log" "$PWD")" "split syscalls preserve writes, inherited cwd and failed-write filtering"

report
