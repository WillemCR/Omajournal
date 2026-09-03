#!/usr/bin/env bash
# Integration tests: run the CLI end to end in an isolated HOME with a stub agent.
#
# Each `# ---` block is one scenario and starts with fresh_home, so scenarios
# cannot leak state into each other. The CLI is always invoked as a separate
# process ("$J" ...), exactly as a user or the timer would, so these tests
# cover argument parsing, exit codes, file layout and JSON output together.
# The stub agent (`cat {prompt_file} > {output_file}`) makes the review note
# contain the prompt itself; because the prompt ends with one `## <Advisor>`
# section per advisor, the note comes out correctly structured without any
# real model. Scenarios that need to inspect what was sent use an "echo"
# agent and grep the note for a marker string.
cd "$(dirname "$0")" && source ./lib.sh
mkdir -p "$ROOT/tests/.tmp"

# --- refusal on an empty journal (exit 2)
fresh_home
"$J" review weekly --now >/dev/null 2>"$HOME/err"; rc=$?
assert_eq 2 "$rc" "empty journal refuses with exit 2"
assert_match 'no entries' "$(cat "$HOME/err")" "refusal message"
assert_fail test -e "$HOME/Journal/reviews"

# --- three fake entries, then review weekly --now with stub agent
fresh_home
OMAJOURNAL_NOW=2026-09-01T08:00:00+00:00 "$J" open >/dev/null
OMAJOURNAL_NOW=2026-09-02T18:30:00+00:00 "$J" new interaction --name Sanne >/dev/null
OMAJOURNAL_NOW=2026-09-03T09:15:00+00:00 "$J" new rant >/dev/null
assert_ok test -f "$HOME/Journal/2026/09/2026-09-01.md"
assert_match $'^---\ndate: 2026-09-01\n' "$(cat "$HOME/Journal/2026/09/2026-09-01.md")" "daily creates frontmatter from template"
assert_match $'\n## 18:30 interaction @Sanne\n' "$(cat "$HOME/Journal/2026/09/2026-09-02.md")" "interaction heading carries @Sanne"
assert_eq 1 "$("$J" list --with Sanne --json | jq length)" "list --with Sanne --json finds it"
assert_eq Sanne "$("$J" list --with sanne --json | jq -r '.[0].with')" "with match is case-insensitive"
assert_eq 3 "$("$J" list --json | jq length)" "list all"
assert_eq 1 "$("$J" list --template rant --json | jq length)" "list --template"
assert_eq 2 "$("$J" list --from 2026-09-02 --json | jq length)" "list --from"
assert_eq rant "$("$J" show 2026-09-03 --json | jq -r '.entries[0].template')" "show --json"

"$J" config set reviews.min_coverage 0.5 >/dev/null     # 3/7 = 0.43 is below this
out=$("$J" review weekly --now 2>"$HOME/err"); rc=$?
assert_eq 0 "$rc" "review exits 0"
assert_match 'low coverage: entries on 3 of 7 days \(0\.43 < 0\.5, 0 private\)' "$(cat "$HOME/err")" "low-coverage warning printed"
"$J" config set reviews.min_coverage 0.3 >/dev/null
"$J" review weekly --now >/dev/null 2>"$HOME/err"
assert_fail grep -q 'low coverage' "$HOME/err"
note="$HOME/Journal/reviews/2026-09-03-weekly.md"
assert_eq "$note" "$out" "review prints note path"
assert_ok test -f "$note"
assert_match $'^---\nschedule: weekly\nwindow_start: 2026-08-28\nwindow_end: 2026-09-03\nadvisors: \[critic, patterns, summary\]\ngenerated_at: 2026-09-03T09:15:00\+00:00\n---\n' "$(cat "$note")" "note frontmatter"
assert_eq $'Critic\nPatterns\nSummary' "$(grep -E '^## ' "$note" | sed 's/^## //')" "one section per advisor, in order"
assert_eq 2026-09-03T09:15:00+00:00 "$(cat "$HOME/.local/state/omajournal/last-run/weekly.txt")" "last-run updated"
assert_ok test -z "$(ls -A "$HOME/.local/state/omajournal/run" 2>/dev/null)"   # prompt/output cleaned up
assert_match 'review weekly agent=stub exit=0' "$(cat "$HOME/.local/state/omajournal/log.txt")" "log line"
assert_eq 3 "$("$J" list --json | jq length)" "review note is not listed as an entry"

# --- not due without --now; due after cadence; catch-up window starts at last run
assert_match 'not due' "$("$J" review weekly 2>&1)" "not due without --now"
assert_eq false "$("$J" schedules --json | jq -r '.[] | select(.name=="weekly") | .due')" "schedules --json due=false"
OMAJOURNAL_NOW=2026-09-10T09:00:00+00:00 "$J" new note >/dev/null
OMAJOURNAL_NOW=2026-09-10T09:00:00+00:00 "$J" review weekly >/dev/null 2>&1; rc=$?
assert_eq 0 "$rc" "due after 7 days runs without --now"
assert_match 'window_start: 2026-09-03' "$(cat "$HOME/Journal/reviews/2026-09-10-weekly.md")" "catch-up window starts at last run"

# --- private day excluded from the prompt (stub echoes the prompt into the note)
fresh_home
OMAJOURNAL_NOW=2026-09-02T08:00:00+00:00 "$J" open >/dev/null
OMAJOURNAL_NOW=2026-09-03T08:00:00+00:00 "$J" open >/dev/null
sed -i 's/^private: false.*/private: true/' "$HOME/Journal/2026/09/2026-09-02.md"
printf 'SECRET_MARKER\n' >>"$HOME/Journal/2026/09/2026-09-02.md"
printf '\n[agents.echo]\ncommand = "cp {prompt_file} {output_file}"\n' >>"$HOME/.config/omajournal/config.toml"
OMAJOURNAL_AGENT=echo "$J" review checkin --now >/dev/null 2>&1
note="$HOME/Journal/reviews/2026-09-03-checkin.md"
assert_ok test -f "$note"
assert_fail grep -q SECRET_MARKER "$note"
assert_eq 1 "$("$J" list --json | jq '[.[] | select(.private)] | length')" "list marks private day"
# all-private window refuses
sed -i 's/^private: false.*/private: true/' "$HOME/Journal/2026/09/2026-09-03.md"
"$J" review checkin --now >/dev/null 2>&1; assert_eq 2 "$?" "window with only private days refuses"

# --- agent failure: no partial note, exit 1
fresh_home
"$J" open >/dev/null
printf '\n[agents.bad]\ncommand = "exit 3"\n' >>"$HOME/.config/omajournal/config.toml"
OMAJOURNAL_AGENT=bad "$J" review checkin --now >/dev/null 2>&1; assert_eq 1 "$?" "failing agent exits 1"
assert_fail test -e "$HOME/Journal/reviews/2026-09-03-checkin.md"
assert_fail test -e "$HOME/.local/state/omajournal/last-run/checkin.txt"
assert_match 'exit=3 .*FAILED' "$(cat "$HOME/.local/state/omajournal/log.txt")" "failure logged"

# --- word targets: schedule beats advisor beats config default (stub echoes the prompt)
fresh_home
"$J" open >/dev/null
"$J" review checkin --now >/dev/null 2>&1
assert_match 'Target length: about 250 words' "$(cat "$HOME/Journal/reviews/2026-09-03-checkin.md")" "schedule words_per_advisor wins"
sed -i '/^words_per_advisor/d' "$HOME/.config/omajournal/schedules/checkin.toml"
sed -i 's/^enabled: true/enabled: true\nwords: 120/' "$HOME/.config/omajournal/advisors/coach.md"
"$J" review checkin --now >/dev/null 2>&1
assert_match 'Target length: about 120 words' "$(cat "$HOME/Journal/reviews/2026-09-03-checkin.md")" "advisor words used when schedule is silent"
sed -i '/^words: /d' "$HOME/.config/omajournal/advisors/coach.md"
"$J" config set reviews.default_words_per_advisor 90 >/dev/null
"$J" review checkin --now >/dev/null 2>&1
assert_match 'Target length: about 90 words' "$(cat "$HOME/Journal/reviews/2026-09-03-checkin.md")" "config default used last"

# --- review --due: a failing agent makes the whole run exit 1
fresh_home
"$J" open >/dev/null
printf '\n[agents.bad]\ncommand = "exit 3"\n' >>"$HOME/.config/omajournal/config.toml"
OMAJOURNAL_AGENT=bad "$J" review --due >/dev/null 2>&1; assert_eq 1 "$?" "--due propagates agent failure"

# --- catch-up without a tty in prompt mode: notifies, never runs a review
fresh_home
"$J" config set reviews.catch_up_on_open prompt >/dev/null
OMAJOURNAL_NOW=2026-09-01T08:00:00+00:00 "$J" open </dev/null >/dev/null 2>&1
"$J" open </dev/null >/dev/null 2>&1
assert_fail test -e "$HOME/Journal/reviews"
assert_match 'catch-up checkin due, notified' "$(cat "$HOME/.local/state/omajournal/log.txt")" "notify path logged"
"$J" open </dev/null >/dev/null 2>&1
assert_eq 2 "$(grep -c 'catch-up checkin due, notified' "$HOME/.local/state/omajournal/log.txt")" "notified once per day (09-01 and 09-03), not per open"

# --- review --due runs only due schedules
fresh_home
"$J" open >/dev/null
"$J" review weekly --now >/dev/null 2>&1
"$J" review --due >/dev/null 2>"$HOME/err"
assert_ok test -f "$HOME/Journal/reviews/2026-09-03-checkin.md"
assert_match "'weekly' not due" "$(cat "$HOME/err")" "--due skips weekly"

# --- git opt-in: every save is a commit
fresh_home
"$J" git init >/dev/null
"$J" open >/dev/null
"$J" new task >/dev/null
assert_eq 2 "$(git -C "$HOME/Journal" log --oneline | wc -l)" "two commits after two saves"
assert_eq "journal: 2026-09-03 task" "$(git -C "$HOME/Journal" log -1 --format=%s)" "commit message"
assert_eq true "$("$J" config get git.enabled)" "git.enabled set"

# --- config set keeps comments and string quoting
fresh_home
"$J" config set editor nvim >/dev/null
assert_match '^editor = "nvim"   # fallback' "$(grep '^editor' "$HOME/.config/omajournal/config.toml")" "string stays quoted, comment kept"
"$J" config set reviews.min_coverage 0.5 >/dev/null
assert_eq 0.5 "$("$J" config get reviews.min_coverage)" "number stays bare"
"$J" config set git.enabled true >/dev/null
assert_eq '"if-remote"' "$(grep '^push' "$HOME/.config/omajournal/config.toml" | sed 's/push = //; s/ *#.*//')" "other keys untouched"

# --- templates list follows the directory
fresh_home
rm "$HOME/.config/omajournal/templates/rant.md"
assert_fail grep -q rant <<<"$("$J" templates)"
"$J" new rant >/dev/null 2>&1; assert_eq 1 "$?" "deleted template is refused"
assert_eq 8 "$("$J" templates --json | jq length)" "templates --json count"

# --- interaction without name and without tty fails cleanly
fresh_home
"$J" new interaction </dev/null >/dev/null 2>&1; assert_eq 1 "$?" "interaction needs --name without tty"

# --- hint
assert_match 'o\.bind\("SUPER \+ SHIFT \+ J", "Journal", \{ launch = "journal open" \}\)' "$("$J" hint)" "hint prints bind line"

# --- setup writes exactly the documented files and uninstall removes them
fresh_home
"$J" setup >/dev/null 2>&1
assert_ok test -L "$HOME/.local/bin/journal"
assert_match "ExecStart=$J review --due" "$(cat "$HOME/.config/systemd/user/omajournal.service")" "service ExecStart"
assert_match 'OnCalendar=\*-\*-\* 09:00:00' "$(cat "$HOME/.config/systemd/user/omajournal.timer")" "timer schedule"
"$J" setup --uninstall >/dev/null 2>&1
assert_fail test -e "$HOME/.local/bin/journal"
assert_fail test -e "$HOME/.config/systemd/user/omajournal.timer"
assert_ok test -d "$HOME/.config/omajournal"

report
