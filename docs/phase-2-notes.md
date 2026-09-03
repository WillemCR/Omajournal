# Phase 2 notes: what the Quickshell panel needs from the CLI

Phase 1 stops here. No QML beyond the no-op `Service.qml` the manifest requires. This file
lists what the panel will consume and what the CLI still lacks for it, so the design review
can start from facts.

## Ground rules the panel inherits

- Files are the source of truth. The panel reads and writes the same files through the CLI;
  it never keeps state the CLI cannot rebuild.
- The panel must not launch an agent on its own; it calls `journal review ...` and shows the
  result. Privacy behaviour (private days, no logging of prompts) stays in the CLI.
- Every panel action maps to one CLI call listed below, so the panel can be driven from a
  terminal for debugging.

## CLI calls the panel will consume (all exist today)

| Panel need | Call | Shape |
|---|---|---|
| Template grid | `journal templates --json` | `[{name, file, has_frontmatter}]` |
| "New entry" button | `journal open --template T [--name N]` | prints file path; launches editor and blocks until it exits |
| Today's entries | `journal list --from <today> --to <today> --json` | `[{date,time,template,with,private,body}]` |
| Recent history / streak | `journal list --from <d> --json` | same |
| Read one day | `journal show <date> --json` | `{date,file,frontmatter,entries}` |
| Review status badges | `journal schedules --json` | `[{name,enabled,due,last_run,next_due,...}]` |
| Run a review now | `journal review <name> --now` | prints note path, exit 0/1/2 |
| Advisor toggles | `journal advisors --json` | `[{id,name,enabled,words}]` |
| Settings | `journal config get/set` | plain text |

All JSON is documented in `docs/json.md` and covered by `tests/integration.sh`.

## Gaps to close in the CLI before or during Phase 2

1. **A single status call.** The panel will poll one thing, not five. Proposed:
   `journal status --json` returning `{today: {file, entries: n, private}, streak_days,
   due: [schedule...], last_review: {schedule, file, generated_at}}`.
2. **Non-blocking open.** `journal open` waits for the editor so it can commit on exit. A
   panel wants to fire and forget. Proposed: `journal open --detach`, which spawns the
   editor and a watcher that commits when the editor exits, then returns immediately.
3. **Review progress.** A review can take minutes. The panel needs a "running" state.
   Proposed: `journal review` writes `~/.local/state/omajournal/running/<schedule>` while an
   agent runs, and `journal status --json` reports `running: [...]`.
4. **Read a review note as JSON.** `journal reviews list --json` and `journal reviews show
   <file> --json` returning frontmatter plus `{advisor, body}` sections, mirroring `show`.
5. **Change notifications.** Rather than polling, the panel can watch the three roots with
   a `FileSystemWatcher`. No CLI change needed, but the CLI should keep writing files
   atomically (write tmp, rename) so watchers never see half-written notes. Today notes and
   entries are written in one `printf`/append; config is written via tmp+rename.
6. **Mood and sleep capture.** The panel will want to set `mood:`/`sleep:` in the day's
   frontmatter without opening the editor. Proposed: `journal set-fm <date> <key> <value>`.
7. **Interaction name prompt.** `journal new interaction` asks on the TTY when `--name` is
   missing; the panel must always pass `--name`.
8. **Advisor enable/disable.** Today that is an edit to the advisor file's frontmatter.
   Proposed: `journal advisors enable|disable <id>`.

## Design questions for the review

- Is the panel a `panel` kind (summoned floating window) or a `bar-widget` plus a `menu`?
  The hotkey already opens the editor directly, so the panel's job is review and history,
  not writing.
- Should the panel show review text inline, or open the note in Omawrite? Inline means
  rendering Markdown in QML; opening in Omawrite keeps the "no editor" rule.
- How loud should "review due" be? A bar badge is enough; notifications already exist.
