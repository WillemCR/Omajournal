---
name: omajournal
description: Drive the omajournal CLI (`journal`): append Markdown journal entries, list and read them as JSON, run advisor reviews through a configured coding agent, and manage its config. Use when the user asks to journal, log an interaction, review their week, or inspect their journal files.
---

# omajournal for coding agents

`journal` is a bash CLI. Everything is a file under three roots; there is no daemon or
database. Read this before touching any of them.

## Safety rules

- The tool writes only under `~/.config/omajournal`, `~/.local/state/omajournal` and the
  configured `journal_dir` (default `~/Journal`). Keep it that way when editing files by hand.
  The one exception is `journal setup`, which installs a PATH symlink and systemd user units.
- Never send entries anywhere except through `journal review`, and never review a day whose
  frontmatter says `private: true` (or `yes`/`on`). The CLI enforces this; do not bypass it by reading files
  yourself and pasting them into a prompt.
- Do not modify `~/.config/hypr/bindings.lua` on the user's behalf; `journal hint` prints the
  line for them.
- Do not edit review notes under `<journal_dir>/reviews/`; regenerate with `journal review`.

## Commands

```
journal open [--template T] [--date YYYY-MM-DD] [--name N]   # append a section, open the editor
journal edit <date|file> [--detach]                         # edit existing file, no appended section
journal new T [--name N]                                    # same as open --template T
journal add "text"                                          # a note entry, no editor; exit 2 when blank
journal list [--from D] [--to D] [--with NAME] [--template T] [--json]
journal show <date> [--json]
journal set-fm <date> <key> <value>                         # mood 1-10, sleep hours, private true/false
journal status --json                                       # today, streak, due, running, last review
                                                            # (a section still holding only its template is not an entry)
journal review <schedule> [--now] | --due                   # --now forces; --due runs all due
journal reviews list [--json] | show <date-schedule> [--json]
journal templates | advisors | schedules  [--json]
journal advisors enable|disable <id>
journal config get <key> | set <key> <value>                # keys like journal_dir, git.enabled
journal git init | status
journal setup [--uninstall]                                 # PATH symlink + daily 09:00 timer
journal hint                                                # Hyprland bind line
```

Exit codes: 0 ok, 1 error, 2 refused (nothing to do). JSON shapes: `docs/json.md`.

Useful environment variables when scripting: `OMAJOURNAL_NO_EDITOR=1` skips launching the
editor after `open`/`new`; `OMAJOURNAL_AGENT=<name>` overrides `[agent] default` for one
review; `OMAJOURNAL_NOW=<iso>` pins the clock (tests).

## File formats

Entry, one file per day at `<journal_dir>/YYYY/MM/YYYY-MM-DD.md`:

```markdown
---
date: 2026-09-03
mood: 6          # optional 1-10
sleep: 7.5       # optional hours
private: false   # true = excluded from every review
---

## 08:12 daily
...

## 17:40 interaction @Sanne
...
```

Sections are appended in time order under `## HH:MM <template> [@Name]`. Only that heading
shape is parsed; anything else is body text. To add an entry programmatically, prefer
`OMAJOURNAL_NO_EDITOR=1 journal new <template> [--name N]` and then edit the file.

Template: `templates/<name>.md`, body with `{{date}}`, `{{time}}`, `{{name}}` placeholders;
an optional frontmatter block becomes the day's frontmatter on the first entry of the day.

Advisor: `advisors/<id>.md`, frontmatter `name`, `enabled`, `words`, then the prompt body.

Schedule: `schedules/<name>.toml` with `enabled`, `window_days`, `cadence_days`,
`advisors = [...]`, `words_per_advisor` (beats the advisor's own `words`, which beats
`reviews.default_words_per_advisor`).

Config: `config.toml`, flat sections. Agent adapters are one-line commands with
`{prompt_file}` and `{output_file}` placeholders; a stub for testing is
`command = "cat {prompt_file} > {output_file}"`.

## Typical tasks

- "Log that I talked to Sanne": `journal new interaction --name Sanne`.
- "What did I write this week?": `journal list --from <7 days ago> --json`.
- "Run my weekly review now": `journal review weekly --now` (prints the note path).
- "Why didn't the review run?": `journal schedules` shows due/next-due; `~/.local/state/omajournal/log.txt` has one line per run with the agent exit code.
- "Switch to Codex": `journal config set agent.default codex`.
