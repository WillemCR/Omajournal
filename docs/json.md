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
    "next_due": "2026-09-10",
    "file": "/home/me/.config/omajournal/schedules/weekly.toml"
  }
]
```

`due` is computed against today: `true` when never run or when
`today - date(last_run) >= cadence_days`. `next_due` is `null` when never run.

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
