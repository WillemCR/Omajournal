# omajournal

A local-first journal for [Omarchy](https://omarchy.org) 4 "Quattro". Plain Markdown, one
file per day, written in Omawrite, reviewed on a schedule by whatever coding agent you
already have installed.

**Community plugin.** Not affiliated with omacom, 37signals or the Omarchy project.

<p>
  <img src="docs/images/today.png" width="49%" alt="The Today panel: mood, sleep, three entries, a private-day switch and nine templates">
  <img src="docs/images/review.png" width="49%" alt="A check-in review by the Coach advisor, read inside the panel">
</p>

Both screenshots use sample entries and a sample review.

- One hotkey opens today's file at the right template.
- A bar panel for quick capture, mood and sleep, review status and reading reviews.
- Entries are Markdown you can read without this tool. No database, no server, no accounts.
- "Advisors" are editable prompt files. "Schedules" bundle advisors with a window and a
  cadence. A `systemd --user` timer runs whatever is due at 09:00.
- Bring your own agent: adapters for Claude Code, Codex and OpenCode ship in the config; any
  other tool is a one-line command template.
- Optional git: every save is a commit, so you (or an agent) can recover from any mess.

This is an early release (0.2). Bug reports and feedback are welcome in the
[issues](https://github.com/WillemCR/Omajournal/issues). `docs/phase-2-notes.md` lists what
the panel does today and what is still to come.

## Install

Requirements: bash 5, jq, GNU coreutils, util-linux (`setsid`, `flock`), git (only if you enable it), `notify-send`
(optional), Omawrite (or any editor via `$EDITOR`). All present on a stock Omarchy install.

```sh
omarchy plugin add https://github.com/WillemCR/Omajournal.git
~/.config/omarchy/plugins/willemcr.omajournal/bin/journal setup
```

From a local checkout, `omarchy plugin add /path/to/omajournal` also works (the path must
be a git repository with at least one commit; Omarchy clones it).

`journal setup` changes three things outside the journal's own directories, and says so:

- symlinks `~/.local/bin/journal` to the plugin's `bin/journal`;
- writes `~/.config/systemd/user/omajournal.{service,timer}` and enables the timer
  (`OnCalendar=*-*-* 09:00:00`, `Persistent=true`), which runs `journal review --due`;
- writes `~/.config/systemd/user/omajournal-nudge.{service,timer}` and enables the timer
  (`OnCalendar=*-*-* 20:00:00`, not persistent), which runs `journal nudge`.

Check the timers with `systemctl --user list-timers 'omajournal*'`; turn them off with
`systemctl --user disable --now omajournal.timer omajournal-nudge.timer`.

The CLI works independently of the panel. To add the panel to your bar:

```sh
omarchy plugin enable willemcr.omajournal --section center
```

Click the journal pill to open Today; middle-click starts a new entry. Today includes
mood 1–10, sleep in half-hour steps (typed values accept one decimal), a private-day toggle,
and your template grid. Reviews shows schedules, elapsed running time, outcomes and notes;
select a note to read it one advisor at a time or open it in your editor. Settings controls
advisors, catch-up behavior and notifications.

Tab/Shift+Tab moves through controls; Enter/Space activates buttons. Escape returns to the
previous view or closes the panel. With the panel background focused, `n`, `r`, and `s`
open capture, reviews, and settings. Ctrl+Left/Right switches neighboring bar panels.

Reviews continue if the panel closes or the shell reloads. Results are shared between
monitors and timer runs. A schedule can only run once at a time; failures remain visible
until the next outcome for that schedule. Today shows failures and reviews from the last
three days; Reviews shows every outcome, refusals included. A schedule only reads as due when
it has writing to review. Review previews display selectable plain Markdown.
The full editor remains available for reading and writing.

## Hotkey

```sh
journal hint
```

prints the line to add to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + J", "Journal", { launch = "journal open" })
o.bind("SUPER + SHIFT + R", "Journal note", "journal add --prompt")
```

and, for the panel, these two. The unbind frees the key from the stock Obsidian launcher:

```lua
hl.unbind("SUPER + SHIFT + O")
o.bind("SUPER + SHIFT + O", "Journal panel", "omarchy-shell shell toggle willemcr.omajournal")
```

`SUPER+SHIFT+R` asks for one line and saves it as a `note` entry, without opening the editor.

The tool never edits that file.

## Use

```
journal open [--template T] [--date YYYY-MM-DD]   # today, appends a section, opens Omawrite
journal open --detach                             # same, returns at once (the panel uses this)
journal edit 2026-09-03 [--detach]                  # open existing day, no new section
journal new interaction --name Sanne              # heading becomes "## 17:40 interaction @Sanne"
journal add "called the bank, sorted"             # a note entry, no editor; --prompt asks in a menu
journal list [--from D] [--to D] [--with NAME] [--template T] [--json]
journal show 2026-09-03 [--json]
journal set-fm 2026-09-03 mood 6                  # mood, sleep, private without the editor
journal status --json                             # today, streak, due, running, last review
journal review weekly --now                       # run a schedule regardless of cadence
journal review --due                              # what the timer runs
journal nudge                                     # notify if nothing is written today (evening timer)
journal reviews list [--json] | show 2026-09-03-weekly [--json]
journal templates | advisors | schedules [--json]
journal advisors enable|disable coach
journal config get journal_dir | set git.push always
journal git init | status
journal hint | setup [--uninstall]
```

Exit codes: 0 ok, 1 error, 2 refused (for example an empty window). JSON shapes are
documented in `docs/json.md`. `SKILL.md` tells a coding agent how to drive all of this.

### Files

```
~/.config/omajournal/
  config.toml              # flat name/value pairs
  templates/*.md           # 9 shipped; edit, delete, add. The list is whatever is there.
  advisors/*.md            # 4 shipped: critic, coach, patterns, summary
  schedules/*.toml         # 2 shipped: weekly (7-day window, every 7), checkin (5 / 2)
~/.local/state/omajournal/
  last-run/<schedule>.txt  # ISO timestamp of the last successful run
  running/<schedule>       # pid, agent, start while an agent runs (status ignores dead pids)
  results/<schedule>.json   # latest ready/refused/failed outcome, no entry or agent-output text
  locks/<schedule>          # flock prevents duplicate reviews from timer/terminal/panels
  notified/<schedule>.txt  # date of the last "review due" notification (one per day)
  log.txt                  # one line per action: timestamp, schedule, agent, exit code
~/Journal/                 # journal_dir, configurable
  2026/09/2026-09-03.md
  reviews/2026-09-03-weekly.md
```

Defaults are copied into `~/.config/omajournal/` on first run only when the target does not
exist. Updates never overwrite your files.

The config files are a flat TOML subset: `key = value`, `[section]` and `[a.b]` headers,
quoted strings (with `\"` and `\\` escapes), bare numbers and booleans, one-line arrays of
strings, `#` comments. No multi-line strings, inline tables or dotted keys.

### Entry format

```markdown
---
date: 2026-09-03
mood: 6          # optional, 1-10
sleep: 7.5       # optional, hours
private: false   # true = excluded from every review
---

## 08:12 daily
...

## 17:40 interaction @Sanne
...
```

Templates use `{{date}}`, `{{time}}` and `{{name}}` (interaction asks for the name if you
do not pass `--name`). Names are trimmed and must fit on one line; an interaction needs
a nonblank name. A template with its own frontmatter block provides the day's
frontmatter on the first entry of the day; later entries append only their section.

A section still holding exactly its template is not an entry: it is left out of `list`,
`status`, streaks and reviews, and a day with nothing else counts as empty. Opening the same
template again without writing reuses that section, which keeps the time it was first opened,
so pressing the hotkey twice cannot pile up blanks. The file is never rewritten to remove one.

### Reviews

A schedule such as `schedules/weekly.toml`:

```toml
name = "weekly"
enabled = true
window_days = 7        # entries covered
cadence_days = 7       # days between runs
advisors = ["critic", "patterns", "summary"]
words_per_advisor = 300
```

`journal review weekly --now` collects the window's entries (skipping `private: true` days
and everything under `reviews/`), refuses with exit 2 if there are none, warns if fewer
than `min_coverage` of the days have entries, builds one prompt (framing, language, empty
dates, the entries, then one section per enabled advisor with its word target), runs the
agent with a 10 minute timeout, and writes `reviews/<date>-<schedule>.md` with frontmatter
and one `##` section per advisor. A failed agent run writes no review note; its outcome is available through `status --json`. Word target precedence:
the schedule's `words_per_advisor`, then the advisor's own `words` (the shipped advisors set
none), then `reviews.default_words_per_advisor`.

When you run `journal open` and a schedule is overdue, the CLI asks once whether to run it
over the full missed span (`catch_up_on_open = "prompt" | "auto" | "never"`). From a
hotkey there is no terminal to ask on, so `prompt` sends a desktop notification naming the
command instead, at most once per schedule per day; `auto` runs it regardless. The timer runs due schedules without asking.
One catch-up run per schedule, never one per missed interval. A gap longer than twice the
schedule's `window_days` gets the normal window instead, so one new entry after two months
away is not reviewed as 1 day of 60. Older entries stay in the journal but are not reviewed.

### Nudge

At 20:00, `journal nudge` sends one low-urgency notification if nothing is written today. A
mood or an untouched template does not count as writing. If the machine is off at 20:00 it
is skipped, not delayed. Turn it off with `journal config set nudge.enabled false`.

## Privacy

Running a review sends the entries in that window to the agent you configured, and
therefore to that agent's provider. Nothing else leaves the machine: there is no telemetry
and no network access other than `git push` (if you enable it) and the agent's own traffic.

`private: true` in a day's frontmatter excludes that whole day from every review, always
(`yes` and `on` are accepted too, in any case).
Prompts and agent output are deleted after each run; `log.txt` records only timestamps,
schedule names, the agent name and exit codes.

## Agent adapters

Set `[agent] default` to one of these keys, or add your own `[agents.<name>]` with a
`command` containing `{prompt_file}` and `{output_file}`. The command runs through
`bash -c` in a private scratch directory, so `cwd` is never your journal or a project.

Your entries are untrusted text as far as the agent is concerned, so the shipped commands
give it no tools: a review needs a model, not a shell. Keep that property if you write
your own adapter.

| key | command | verified |
|---|---|---|
| `claude` | `claude -p --tools '' --output-format text < {prompt_file} > {output_file}` | Live run with the original command produced a correctly sectioned note; `--tools ''` ("disable all tools") checked against `claude --help`. |
| `codex` | `codex exec - --sandbox read-only --ephemeral --skip-git-repo-check -o {output_file} < {prompt_file} > /dev/null` | Flags checked against the `codex exec` CLI definition (`-` reads the prompt from stdin, `-o` writes the last message). Not run live. |
| `opencode` | `opencode run < {prompt_file} > {output_file}` | Checked against the `opencode run` source: piped stdin is appended to the message. Its default output starts with a `> agent · model` header line, which lands above the first advisor section and is dropped when sections are extracted. OpenCode has no flag to disable tools; configure an agent without tools in its own config and add `--agent <name>` here. Not run live. |

If you see `_(no output from the agent for this advisor)_` in a note, the agent did not
use the `## <Advisor>` headings the prompt asks for; the raw text is kept under
`## Unstructured output` so nothing is lost.

## Git (opt-in)

```sh
journal git init      # creates a repo in journal_dir if needed, sets git.enabled = true
journal git status
```

With `commit_on_save = true`, editor exits through `journal open` and `journal edit` commit as `journal: <date> <template>`;
review notes commit as `journal: review <schedule> <date>`. `push = "if-remote"` pushes
only when a remote is configured; `"always"` and `"never"` do what they say. If you have no
git identity configured, commits use `omajournal <omajournal@localhost>`.

## Uninstall

```sh
journal setup --uninstall              # timer, units and PATH symlink
omarchy plugin remove willemcr.omajournal
```

Your entries in `journal_dir`, your config in `~/.config/omajournal` and the state
directory are left alone. Delete them yourself if you want them gone.

## Development

`bin/journal` is heavily commented on purpose: it doubles as a walkthrough of the design
and of the bash idioms it uses. `docs/design-review.md` records the choices that were
revisited after the first version and what changed.

The CLI is a single annotated Bash script (`bin/journal`) plus jq. The spec suggested moving to
Go or Rust past roughly 600 lines. Bash won because Omarchy installs a plugin with a plain
`git clone` and has no build hook, so a compiled binary would have to be committed or built
by the user. The file is split into numbered sections and can be sourced for unit tests. If
it keeps growing, Go is the intended next step; the JSON shapes and file formats are the
contract to preserve.

```sh
tests/run.sh           # unit + integration + manifest checks
tests/run.sh --trace   # also runs the integration suite under strace
bash tests/panel.sh    # offscreen QML check; does not open a desktop panel
```

The `--trace` run checks filesystem writes recorded during the integration suite,
including syscalls split across log lines. Relative paths are resolved against the
decoded dirfd or tracked per-process cwd. It fails on observed writes outside
`~/.config/omajournal`, `~/.local/state/omajournal` and `journal_dir`, allowing
`journal setup`'s two documented locations and the harness's scratch paths, `/dev`,
`/proc` and `/tmp`. Tracing, test or parser failures also fail the audit.
Last working-tree run: clean, 2026-11-09. It needs `strace`; when missing, the audit
reports that it was skipped. The suite pins `TZ=UTC` and shadows `systemctl` with a no-op,
because `systemctl --user` reaches the real user manager whatever `HOME` is; the trace
cannot see that side effect either, so keep the stub if you touch `journal setup`.

The panel check uses the installed Omarchy UI components and QtTest, a temporary journal,
and a stub agent/editor. It renders offscreen, replacing the desktop layer-surface window
with a test stand-in so it cannot take desktop focus. It exercises capture, keyboard focus,
errors and review reading, and saves a panel image under `tests/.tmp/`. The real layer-surface
window is not covered. No real journal or shell configuration is changed.

`tests/manifest.sh` mirrors the checks in Omarchy's `omarchy-plugin-validate` (required
fields, `schemaVersion` as a number, id charset, no `omarchy.*` namespace, entry point
present and relative, no symlinks) so the manifest can be checked without an Omarchy host.

## License

MIT.
