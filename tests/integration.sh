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
assert_eq refused "$("$J" status --json | jq -r ' .results[0].outcome')" "status: empty review reports refusal"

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

# --- catch-up: up to twice the window covers the gap, past that the normal window
fresh_home
"$J" new note >/dev/null
"$J" review weekly --now >/dev/null 2>&1
OMAJOURNAL_NOW=2026-09-17T09:00:00+00:00 "$J" new note >/dev/null
OMAJOURNAL_NOW=2026-09-17T09:00:00+00:00 "$J" review weekly >/dev/null 2>&1
assert_match 'window_start: 2026-09-03' "$(cat "$HOME/Journal/reviews/2026-09-17-weekly.md")" "14-day gap on a 7-day window covers the whole gap"
OMAJOURNAL_NOW=2026-10-30T09:00:00+00:00 "$J" new note >/dev/null
OMAJOURNAL_NOW=2026-10-30T09:00:00+00:00 "$J" review weekly >/dev/null 2>&1
assert_match 'window_start: 2026-10-24' "$(cat "$HOME/Journal/reviews/2026-10-30-weekly.md")" "long gap falls back to the normal window"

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
assert_eq failed "$("$J" status --json | jq -r '.results[0].outcome')" "status: failed review is persisted"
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
OMAJOURNAL_NOW=2026-08-31T08:00:00+00:00 "$J" open </dev/null >/dev/null 2>&1
assert_fail grep -q 'catch-up' "$HOME/.local/state/omajournal/log.txt"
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

# --- Phase 2 surface: status, set-fm, reviews, advisors enable/disable, open --detach
fresh_home
st=$("$J" status --json)
assert_eq 0 "$(jq '.today.entries' <<<"$st")" "status: empty day has 0 entries"
assert_eq null "$(jq '.today.file' <<<"$st")" "status: empty day has no file"
assert_eq '[]' "$(jq -c '.due' <<<"$st")" "status: nothing written, nothing due"
assert_eq 'true false' "$(jq -r '.schedules[0] | "\(.due) \(.reviewable)"' <<<"$st")" "status: never-run schedule is due but has nothing to review"
assert_eq 0 "$(jq '.streak_days' <<<"$st")" "status: streak 0 on an empty journal"
"$J" set-fm 2026-09-03 mood 6 >/dev/null
"$J" set-fm 2026-09-03 sleep 7.5 >/dev/null
assert_match $'^---\ndate: 2026-09-03\nprivate: false\nmood: 6\nsleep: 7.5\n---$' "$(cat "$HOME/Journal/2026/09/2026-09-03.md")" "set-fm creates frontmatter-only day and appends keys"
"$J" set-fm 2026-09-03 mood 7 >/dev/null
assert_eq 1 "$(grep -c '^mood:' "$HOME/Journal/2026/09/2026-09-03.md")" "set-fm replaces in place"
"$J" set-fm 2026-09-03 sleep 24.1 >/dev/null 2>&1; assert_eq 1 "$?" "set-fm rejects sleep over 24 hours"
"$J" set-fm 2026-09-03 extra $'x\nprivate: true' >/dev/null 2>&1; assert_eq 1 "$?" "set-fm rejects injected frontmatter lines"
"$J" set-fm 2026-09-03 mood 11 >/dev/null 2>&1; assert_eq 1 "$?" "set-fm rejects mood 11"
"$J" set-fm 2026-09-03 private yes >/dev/null 2>&1; assert_eq 1 "$?" "set-fm private wants true/false"
"$J" set-fm 2026-09-03 date 2026-01-01 >/dev/null 2>&1; assert_eq 1 "$?" "set-fm refuses date"
OMAJOURNAL_NOW=2026-09-02T08:00:00+00:00 "$J" open >/dev/null
"$J" new note >/dev/null
st=$("$J" status --json)
assert_eq 1 "$(jq '.today.entries' <<<"$st")" "status: entry count"
assert_eq '["checkin","weekly"]' "$(jq -c '.due' <<<"$st")" "status: due once there is writing"
assert_eq 7 "$(jq '.today.mood' <<<"$st")" "status: mood from frontmatter"
assert_eq 2 "$(jq '.streak_days' <<<"$st")" "status: streak counts consecutive day files"
assert_eq '[]' "$(jq -c '.running' <<<"$st")" "status: nothing running"
"$J" review checkin --now >/dev/null 2>&1
assert_eq ready "$("$J" status --json | jq -r '.results[0].outcome')" "status: successful review replaces previous outcome"
assert_eq checkin "$("$J" status --json | jq -r '.last_review.schedule')" "status: last_review after a run"
assert_eq '["weekly"]' "$("$J" status --json | jq -c '.due')" "status: checkin no longer due"
assert_eq 1 "$("$J" reviews list --json | jq length)" "reviews list --json"
assert_eq '["coach"]' "$("$J" reviews list --json | jq -c '.[0].advisors')" "reviews list parses advisors array"
shown=$("$J" reviews show 2026-09-03-checkin --json)
assert_eq Coach "$(jq -r '.sections[0].advisor' <<<"$shown")" "reviews show splits sections"
assert_eq 2026-08-30 "$(jq -r '.window_start' <<<"$shown")" "reviews show carries frontmatter"
"$J" reviews show 2026-01-01-weekly >/dev/null 2>&1; assert_eq 2 "$?" "reviews show missing note refuses"
"$J" advisors disable coach >/dev/null
assert_eq false "$("$J" advisors --json | jq '.[] | select(.id=="coach") | .enabled')" "advisors disable"
"$J" advisors enable coach >/dev/null
assert_eq true "$("$J" advisors --json | jq '.[] | select(.id=="coach") | .enabled')" "advisors enable"
"$J" advisors disable nope >/dev/null 2>&1; assert_eq 1 "$?" "advisors disable unknown id"
# Hold the review until assertions finish, even under strace or a busy machine.
cat >"$HOME/bin/blocking-agent" <<'AGENT'
#!/bin/bash
for attempt in {1..600}; do
  [[ -e "$HOME/release-review" ]] && { cat "$1" >"$2"; exit; }
  sleep 0.1
done
exit 1
AGENT
chmod +x "$HOME/bin/blocking-agent"
printf '\n[agents.slow]\ncommand = "blocking-agent {prompt_file} {output_file}"\n' >>"$HOME/.config/omajournal/config.toml"
OMAJOURNAL_AGENT=slow "$J" review weekly --now >/dev/null 2>&1 & review_pid=$!
for attempt in {1..600}; do
  [[ -s "$HOME/.local/state/omajournal/running/weekly" ]] && break
  kill -0 "$review_pid" 2>/dev/null || break
  sleep 0.1
done
assert_eq weekly "$("$J" status --json | jq -r '.running[0].schedule')" "status: running marker while the agent works"
"$J" review weekly --now >/dev/null 2>"$HOME/err"; assert_eq 2 "$?" "concurrent review refused"
assert_match 'already running' "$(cat "$HOME/err")" "duplicate review explains lock"
touch "$HOME/release-review"
assert_ok wait "$review_pid"
assert_eq '[]' "$("$J" status --json | jq -c '.running')" "status: marker gone after the run"
printf '#!/bin/sh\nsleep 1\n' >"$HOME/bin/slow-editor"
chmod +x "$HOME/bin/slow-editor"
"$J" config set editor "$HOME/bin/slow-editor" >/dev/null; "$J" git init >/dev/null
before=$(date +%s%N); OMAJOURNAL_NO_EDITOR= "$J" open --detach --template note >/dev/null; after=$(date +%s%N)
assert_ok test $(( (after - before) / 1000000 )) -lt 800
sleep 2
assert_eq "journal: 2026-09-03 note" "$(git -C "$HOME/Journal" log -1 --format=%s)" "open --detach commits after the editor exits"

# Existing-file edits use the same editor/commit path without appending a template.
count=$(grep -c '^## ' "$HOME/Journal/2026/09/2026-09-03.md")
printf '#!/bin/sh\nprintf "\\nEdited existing entry.\\n" >> "$1"\n' >"$HOME/bin/edit-entry"
chmod +x "$HOME/bin/edit-entry"
"$J" config set editor "$HOME/bin/edit-entry" >/dev/null
OMAJOURNAL_NO_EDITOR= "$J" edit 2026-09-03 >/dev/null
assert_eq "$count" "$(grep -c '^## ' "$HOME/Journal/2026/09/2026-09-03.md")" "edit does not append a section"
assert_eq "journal: edit 2026-09-03" "$(git -C "$HOME/Journal" log -1 --format=%s)" "edit commits after editor exit"
assert_match 'Edited existing entry' "$(cat "$HOME/Journal/2026/09/2026-09-03.md")" "edit launches configured editor"
"$J" edit "$HOME/err" >/dev/null 2>&1; assert_eq 1 "$?" "edit rejects files outside journal/config"
ln -s "$HOME/err" "$HOME/Journal/outside.md"
"$J" edit "$HOME/Journal/outside.md" >/dev/null 2>&1; assert_eq 1 "$?" "edit rejects symlink escapes"
"$J" edit 2026-01-01 >/dev/null 2>&1; assert_eq 2 "$?" "edit missing day refuses without creating it"

# Automatic catch-up must not block detached capture on a model response.
fresh_home
"$J" new note >/dev/null
"$J" config set reviews.catch_up_on_open auto >/dev/null
printf '\n[agents.slow]\ncommand = "sleep 2; cat {prompt_file} > {output_file}"\n' >>"$HOME/.config/omajournal/config.toml"
before=$(date +%s%N); OMAJOURNAL_AGENT=slow "$J" open --detach >/dev/null; after=$(date +%s%N)
assert_ok test $(( (after - before) / 1000000 )) -lt 800
# Wait for both schedules so test cleanup cannot race detached work.
for attempt in {1..100}; do
  [[ -f "$HOME/.local/state/omajournal/last-run/weekly.txt" ]] && break
  sleep 0.1
done
assert_ok test -f "$HOME/Journal/reviews/2026-09-03-weekly.md"

# --- an untouched template is not an entry
fresh_home
"$J" config set editor true >/dev/null
day="$HOME/Journal/2026/09/2026-09-03.md"
"$J" open >/dev/null; "$J" open >/dev/null
assert_eq 1 "$(grep -c '^## ' "$day")" "second open reuses the untouched section"
"$J" new note >/dev/null
assert_eq 2 "$(grep -c '^## ' "$day")" "a different template still gets its own section"
assert_eq 0 "$("$J" list --json | jq length)" "untouched sections are not listed"
assert_eq 0 "$("$J" status --json | jq '.today.entries')" "untouched sections are not counted"
assert_eq 0 "$("$J" status --json | jq '.streak_days')" "untouched day has no streak"
"$J" review checkin --now >/dev/null 2>"$HOME/err"; assert_eq 2 "$?" "untouched day has nothing to review"
"$J" new interaction --name Sanne >/dev/null; "$J" new interaction --name Noor >/dev/null
assert_eq 4 "$(grep -c '^## ' "$day")" "another name gets its own section"
"$J" set-fm 2026-09-03 mood 7 >/dev/null
assert_eq 0 "$("$J" status --json | jq '.streak_days')" "a mood alone is not writing"
sed -i 's/^Takeaway:$/Takeaway: REAL_TEXT/' "$day"
assert_eq 1 "$("$J" list --json | jq length)" "a filled-in section is listed"
assert_eq daily "$("$J" list --json | jq -r '.[0].template')" "and only that one"
assert_eq 1 "$("$J" status --json | jq '.streak_days')" "a filled-in section starts the streak"
"$J" review checkin --now >/dev/null 2>&1
note="$HOME/Journal/reviews/2026-09-03-checkin.md"
assert_ok test -f "$note"
"$J" config set editor stub-editor >/dev/null
"$J" new interaction --name Noor >/dev/null
assert_eq 4 "$(grep -c '^## ' "$day")" "reuse fills the waiting section"
"$J" new interaction --name Noor >/dev/null
assert_eq 5 "$(grep -c '^## ' "$day")" "a written section is never reused"
printf 'Free text without any heading.\n' >"$HOME/Journal/2026/09/2026-09-02.md"
assert_eq 2 "$("$J" status --json | jq '.streak_days')" "a hand-written file with no headings counts"
# what reaches the agent
fresh_home
"$J" config set editor true >/dev/null
printf '\n[agents.echo]\ncommand = "cp {prompt_file} {output_file}"\n' >>"$HOME/.config/omajournal/config.toml"
day="$HOME/Journal/2026/09/2026-09-03.md"
OMAJOURNAL_NOW=2026-09-02T08:00:00+00:00 "$J" open >/dev/null
"$J" new rant >/dev/null; "$J" new note >/dev/null
printf 'WRITTEN_MARKER\n' >>"$day"
OMAJOURNAL_AGENT=echo "$J" review weekly --now >/dev/null 2>&1
note="$HOME/Journal/reviews/2026-09-03-weekly.md"
assert_eq 0 "$(grep -c 'How it should work' "$note")" "untouched sections never reach the agent"

# --- nudge: only on a day with nothing written
fresh_home
"$J" config set editor true >/dev/null
"$J" nudge
assert_match 'Nothing written today' "$(cat "$HOME/notify.log")" "nudge on an empty day, regardless of reviews.notify"
assert_match '-u low' "$(cat "$HOME/notify.log")" "nudge is low urgency"
assert_match 'nudge 2026-09-03' "$(cat "$HOME/.local/state/omajournal/log.txt")" "nudge logged"
rm "$HOME/notify.log"; "$J" open >/dev/null; "$J" nudge
assert_ok test -s "$HOME/notify.log"     # an untouched template is still nothing written
rm "$HOME/notify.log"; printf 'Wrote something.\n' >>"$HOME/Journal/2026/09/2026-09-03.md"; "$J" nudge
assert_fail test -e "$HOME/notify.log"
rm "$HOME/Journal/2026/09/2026-09-03.md"; "$J" config set nudge.enabled false >/dev/null; "$J" nudge
assert_fail test -e "$HOME/notify.log"

# --- add: one-line capture, no editor
fresh_home
f=$("$J" add "bought the" tickets)
assert_match $'^---\ndate: 2026-09-03\nprivate: false\n---\n\n## 09:15 note\n\nbought the tickets$' "$(cat "$f")" "add writes a note section with the text"
"$J" add "second thought" >/dev/null
assert_eq 2 "$("$J" status --json | jq '.today.entries')" "each add is its own entry"
"$J" add "   " >/dev/null 2>&1; assert_eq 2 "$?" "add refuses blank text"
"$J" add >/dev/null 2>&1; assert_eq 2 "$?" "add refuses no text"
fresh_home
OMAJOURNAL_NO_EDITOR=1 "$J" new note >/dev/null
"$J" add "fills the waiting section" >/dev/null
assert_eq 1 "$(grep -c '^## ' "$HOME/Journal/2026/09/2026-09-03.md")" "add reuses an untouched note section"
assert_eq 1 "$("$J" status --json | jq '.today.entries')" "add into a waiting section counts once"
printf '#!/bin/sh\nprintf "from the menu"\n' >"$HOME/bin/omarchy-menu-input"; chmod +x "$HOME/bin/omarchy-menu-input"
assert_match 'Journal/2026/09/2026-09-03\.md$' "$("$J" add --prompt)" "add --prompt prints the file"
assert_match 'from the menu' "$(cat "$HOME/Journal/2026/09/2026-09-03.md")" "add --prompt writes the typed text"
assert_match 'Saved to the journal' "$(cat "$HOME/notify.log")" "add --prompt confirms, the hotkey has no terminal"
printf '#!/bin/sh\nexit 1\n' >"$HOME/bin/omarchy-menu-input"
before=$(cat "$HOME/Journal/2026/09/2026-09-03.md")
"$J" add --prompt >/dev/null 2>&1; assert_eq 2 "$?" "cancelling the prompt is a refusal"
assert_eq "$before" "$(cat "$HOME/Journal/2026/09/2026-09-03.md")" "cancelling the prompt writes nothing"

# --- capture into an editor-saved file without a trailing newline
fresh_home
f=$(OMAJOURNAL_NO_EDITOR=1 "$J" new note)
printf -- '---\ndate: 2026-09-03\nprivate: false\n---\n\n## 09:15 note' >"$f"
"$J" add "NEWLINE_CAPTURE_MARKER" >/dev/null
assert_eq 1 "$("$J" status --json | jq '.today.entries')" "capture below an unterminated heading counts as writing"
assert_eq NEWLINE_CAPTURE_MARKER "$("$J" list --json | jq -r '.[0].body')" "capture preserves the heading and full note body"
"$J" review checkin --now >/dev/null 2>&1
assert_eq 0 "$?" "capture below an unterminated heading is reviewable"

# --- literal names render the same way when opening and checking empty templates
fresh_home
printf 'With {{name}}:\n' >"$HOME/.config/omajournal/templates/interaction.md"
OMAJOURNAL_NO_EDITOR=1 "$J" new interaction --name 'R&D' >/dev/null
assert_eq 0 "$("$J" status --json | jq '.today.entries')" "a rendered ampersand name does not turn an untouched template into writing"
OMAJOURNAL_NO_EDITOR=1 "$J" new interaction --name 'R&D' >/dev/null
assert_eq 1 "$(grep -c '^## ' "$HOME/Journal/2026/09/2026-09-03.md")" "reopening the ampersand name reuses its untouched section"

# --- normalized interaction names, including the terminal prompt
fresh_home
printf 'With {{name}}:\n' >"$HOME/.config/omajournal/templates/interaction.md"
OMAJOURNAL_NO_EDITOR=1 "$J" new interaction --name $'  R&D \t' >/dev/null
OMAJOURNAL_NO_EDITOR=1 "$J" new interaction --name 'R&D ' >/dev/null
day="$HOME/Journal/2026/09/2026-09-03.md"
assert_eq '## 09:15 interaction @R&D' "$(grep '^## ' "$day")" "padded names reuse one normalized heading"
assert_eq 0 "$("$J" status --json | jq '.today.entries')" "padded names leave the template untouched"
printf ' \tR&D \t\n' | OMAJOURNAL_TEST_JOURNAL="$J" script -qec '"$OMAJOURNAL_TEST_JOURNAL" new interaction --no-editor' /dev/null >/dev/null
assert_eq 0 "$?" "a padded name is accepted through the terminal prompt"
assert_eq 1 "$(grep -c '^## ' "$day")" "prompted and explicit names reuse the same section"
printf 'Written after the interaction.\n' >>"$day"
assert_eq R\&D "$("$J" list --with 'r&d' --json | jq -r '.[0].with')" "normalized names round-trip through filtering and JSON"
fresh_home
for name in $' \t ' $'Alice\nBob' $'Alice\rBob'; do
  setsid -w "$J" new interaction --name "$name" --no-editor >/dev/null 2>&1
  assert_eq 1 "$?" "blank or multiline names are rejected before capture"
done
printf ' \t\n' | OMAJOURNAL_TEST_JOURNAL="$J" script -qec '"$OMAJOURNAL_TEST_JOURNAL" new interaction --no-editor' /dev/null >/dev/null
assert_eq 1 "$?" "whitespace-only terminal input is rejected"
assert_fail test -e "$HOME/Journal/2026/09/2026-09-03.md"

# --- hint
hint=$("$J" hint)
assert_match 'o\.bind\("SUPER \+ SHIFT \+ J", "Journal", \{ launch = "journal open" \}\)' "$hint" "hint prints bind line"
assert_match 'o\.bind\("SUPER \+ SHIFT \+ R", "Journal note", "journal add --prompt"\)' "$hint" "hint prints the note bind"
assert_match 'hl\.unbind\("SUPER \+ SHIFT \+ O"\)'$'\n''o\.bind\("SUPER \+ SHIFT \+ O", "Journal panel"' "$hint" "hint frees the stock Obsidian key for the panel"

# --- setup writes exactly the documented files and uninstall removes them
fresh_home
"$J" setup >/dev/null 2>&1
assert_ok test -L "$HOME/.local/bin/journal"
assert_match "ExecStart=$J review --due" "$(cat "$HOME/.config/systemd/user/omajournal.service")" "service ExecStart"
assert_match 'OnCalendar=\*-\*-\* 09:00:00' "$(cat "$HOME/.config/systemd/user/omajournal.timer")" "timer schedule"
assert_match "ExecStart=$J nudge" "$(cat "$HOME/.config/systemd/user/omajournal-nudge.service")" "nudge ExecStart"
assert_match 'OnCalendar=\*-\*-\* 20:00:00' "$(cat "$HOME/.config/systemd/user/omajournal-nudge.timer")" "nudge schedule"
assert_fail grep -q Persistent "$HOME/.config/systemd/user/omajournal-nudge.timer"
"$J" setup --uninstall >/dev/null 2>&1
assert_fail test -e "$HOME/.local/bin/journal"
assert_fail test -e "$HOME/.config/systemd/user/omajournal.timer"
assert_fail test -e "$HOME/.config/systemd/user/omajournal-nudge.timer"
assert_fail test -e "$HOME/.config/systemd/user/omajournal-nudge.service"
assert_ok test -d "$HOME/.config/omajournal"

report
