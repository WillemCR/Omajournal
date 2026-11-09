# JSON shapes

Every command that lists structured data accepts `--json`. Shapes are stable within a
major version; new keys may be added, existing keys are not renamed or removed.

All dates are `YYYY-MM-DD`, times `HH:MM`, timestamps ISO 8601 with offset.
Absent optional values are `null`, never omitted.

## `journal list [--from D] [--to D] [--with NAME] [--template T] --json`

Array of entry objects, chronological. Files under `reviews/` are never included.

```json
[
  {
    "date": "2026-09-03",
    "time": "17:40",
    "template": "interaction",
    "with": "Sanne",
    "file": "/home/me/Journal/2026/09/2026-09-03.md",
    "private": false,
    "body": "Context:\n\nWhat was said:\n..."
  }
]
```

- `with` is the `@Name` parsed from the heading, or `null`.
- `private` reflects the day's frontmatter; private entries are listed but never reviewed.
- `body` is the section text without the heading, leading and trailing blank lines removed.
- A section still holding exactly its template is not an entry and is not listed. The text stays
  in the file; `journal show` without `--json` prints the file as it is.

## `journal show <date> --json`

```json
{
  "date": "2026-09-03",
  "file": "/home/me/Journal/2026/09/2026-09-03.md",
  "frontmatter": { "date": "2026-09-03", "mood": 6, "sleep": 7.5, "private": false },
  "entries": [ { "...": "same object as in list" } ]
}
```

Frontmatter values are typed: numbers become numbers, `true`/`false` booleans, empty
values `null`, everything else strings. Exit 2 if there is no file for that date.

## `journal templates --json`

```json
[ { "name": "daily", "file": "/home/me/.config/omajournal/templates/daily.md", "has_frontmatter": true } ]
```

## `journal advisors --json`

```json
[ { "id": "critic", "name": "Critic", "enabled": true, "words": 300,
    "file": "/home/me/.config/omajournal/advisors/critic.md" } ]
```

`id` is the file stem and is what schedules reference; `name` is the frontmatter
`name` (falls back to `id`) and is the heading used in review notes.

## `journal schedules --json`

```json
[
  {
    "name": "weekly",
    "enabled": true,
    "window_days": 7,
    "cadence_days": 7,
    "advisors": ["critic", "patterns", "summary"],
    "words_per_advisor": 300,
    "last_run": "2026-09-03T09:15:00+02:00",
    "due": false,
    "reviewable": false,
    "next_due": "2026-09-10",
    "file": "/home/me/.config/omajournal/schedules/weekly.toml"
  }
]
```

`due` is computed against today: `true` when never run or when
`today - date(last_run) >= cadence_days`. `reviewable` is `true` when a due schedule has
writing outside private days in the window a scheduled run would cover; it is always `false`
when not due. `next_due` is `null` when never run.

## `journal status --json`

The one call a panel polls. Everything is derived from files on each call.

```json
{
  "today": { "date": "2026-09-03", "file": "/home/me/Journal/2026/09/2026-09-03.md",
             "entries": 3, "private": false, "mood": 6, "sleep": 7.5 },
  "state_dir": "/home/me/.local/state/omajournal",
  "results": [{ "schedule": "weekly", "outcome": "failed", "exit_code": 1,
                "message": "agent 'claude' failed (exit 3); no note written",
                "file": null, "generated_at": "2026-09-03T09:55:00+02:00" }],
  "config": { "editor": "omawrite", "agent": "claude", "catch_up_on_open": "prompt",
              "notify": true, "default_template": "daily", "language": "auto" },
  "streak_days": 4,
  "due": ["weekly"],
  "running": [ { "schedule": "checkin", "agent": "claude", "started_at": "2026-09-03T09:56:05+02:00" } ],
  "last_review": { "file": "...", "schedule": "checkin", "window_start": "2026-08-30",
                   "window_end": "2026-09-03", "advisors": ["coach"], "generated_at": "..." },
  "schedules": [ { "...": "same objects as schedules --json" } ],
  "journal_dir": "/home/me/Journal"
}
```

- `today.file` is `null` when nothing has been written today; `mood` and `sleep` are `null` when unset.
- `today.entries` counts written sections only, so `today.file` can exist while `entries` is 0.
- `due` lists enabled schedules that are both `due` and `reviewable`. A due schedule with nothing to review is left out.
- `streak_days` counts consecutive days with something written, ending today, or yesterday when
  today is still empty. Private days count. A day with only a mood or an untouched template does not.
- `due` lists enabled schedules whose cadence has elapsed. `running` lists reviews in progress
  (a marker whose process has died is discarded). `last_review` is `null` before the first note.

- `state_dir` is the resolved state root, including XDG or `OMAJOURNAL_STATE_DIR` overrides.
- `config` includes the display/settings values consumed by the panel; adapter commands are omitted.
- `results` contains the latest completed outcome per schedule, sorted newest first. `outcome`
  is `ready`, `refused`, or `failed`; `exit_code` is the CLI code (0/2/1). `message` contains
  a summary or coverage warning, never entry text or model output. `file` is the note path on
  success, or null when no note was written. A busy-lock refusal leaves the active run alone.

## `journal edit <date|file> [--detach]`

Opens an existing day or a file inside the journal/config roots, without appending a section.
Symlink targets must remain inside those roots. Prints the resolved path; exits 2 for a
missing file. Both foreground and detached editor exits use the normal git commit policy.

## `journal reviews list --json`

Newest first. Frontmatter only; the body is not read.

```json
[ { "file": "/home/me/Journal/reviews/2026-09-03-weekly.md", "schedule": "weekly",
    "window_start": "2026-08-28", "window_end": "2026-09-03",
    "advisors": ["critic", "patterns", "summary"], "generated_at": "2026-09-03T09:57:29+02:00" } ]
```

## `journal reviews show <file|date-schedule> --json`

The list object plus `sections`, one per `## ` heading in order. Exit 2 if the note does not exist.

```json
{ "file": "...", "schedule": "weekly", "...": "...",
  "sections": [ { "advisor": "Critic", "body": "..." }, { "advisor": "Patterns", "body": "..." } ] }
```

## `journal set-fm <date> <key> <value>`

Prints the file path. Creates a frontmatter-only day file when the day has none. `mood` must be
1 to 10, `sleep` 0 to 24 hours with one decimal, `private` `true` or `false`; `date` cannot be set.

## Review notes

Not a `--json` command, but a stable file format under `<journal_dir>/reviews/<window_end>-<schedule>.md`:

```markdown
---
schedule: weekly
window_start: 2026-08-28
window_end: 2026-09-03
advisors: [critic, patterns, summary]
generated_at: 2026-09-03T09:15:00+02:00
---

## Critic
...

## Patterns
...
```

One `##` section per advisor, in schedule order, headed by the advisor's `name`.
A section the agent did not produce contains the placeholder
`_(no output from the agent for this advisor)_`. If the agent produced no
recognisable sections at all, the whole output is appended under `## Unstructured output`.

## Exit codes

| code | meaning |
|------|---------|
| 0 | ok |
| 1 | error (bad arguments, agent failed, missing file) |
| 2 | refused: nothing to do (no entries in the window, no file for that date, schedule disabled) |
