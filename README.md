# omajournal

> **Annotated branch.** This branch has the same code as `claude/beautiful-project-8hwvse`
> with extensive comments in `bin/journal` and the tests, plus `docs/design-review.md`, a
> second look at the design choices with concrete alternatives. Behaviour is identical;
> `tests/run.sh` passes on both.

A local-first journal for [Omarchy](https://omarchy.org) 4 "Quattro". Plain Markdown, one
file per day, written in Omawrite, reviewed on a schedule by whatever coding agent you
already have installed.

**Community plugin.** Not affiliated with omacom, 37signals or the Omarchy project.

- One hotkey opens today's file at the right template.
- Entries are Markdown you can read without this tool. No database, no server, no accounts.
- "Advisors" are editable prompt files. "Schedules" bundle advisors with a window and a
  cadence. A `systemd --user` timer runs whatever is due at 09:00.
- Bring your own agent: adapters for Claude Code, Codex and OpenCode ship in the config; any
  other tool is a one-line command template.
- Optional git: every save is a commit, so you (or an agent) can recover from any mess.

This is Phase 1: the CLI. The Quickshell panel is Phase 2 and is gated on a design review;
see `docs/phase-2-notes.md`.

## Install

Requirements: bash 5, jq, GNU coreutils, git (only if you enable it), `notify-send`
(optional), Omawrite (or any editor via `$EDITOR`). All present on a stock Omarchy install.

```sh
omarchy plugin add https://github.com/willemcr/omajournal.git
~/.config/omarchy/plugins/willemcr.omajournal/bin/journal setup
```

From a local checkout, `omarchy plugin add /path/to/omajournal` also works (the path must
be a git repository with at least one commit; Omarchy clones it).

`journal setup` does two things outside the journal's own directories, and says so:

- symlinks `~/.local/bin/journal` to the plugin's `bin/journal`;
- writes `~/.config/systemd/user/omajournal.{service,timer}` and enables the timer
  (`OnCalendar=*-*-* 09:00:00`, `Persistent=true`), which runs `journal review --due`.

Check the timer with `systemctl --user list-timers omajournal.timer`; turn it off with
`systemctl --user disable --now omajournal.timer`.

Enabling the plugin in the Omarchy shell (`omarchy plugin enable willemcr.omajournal`) is
optional in Phase 1: the manifest's `service` entry point is a deliberate no-op stub, there
because the manifest format requires one. The CLI works either way.

## Hotkey

```sh
journal hint
```

prints the line to add to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + J", "Journal", { launch = "journal open" })
```

The tool never edits that file.

## Use

```
journal open [--template T] [--date YYYY-MM-DD]   # today, appends a section, opens Omawrite
journal new interaction --name Sanne              # heading becomes "## 17:40 interaction @Sanne"
journal list [--from D] [--to D] [--with NAME] [--template T] [--json]
journal show 2026-09-03 [--json]
journal review weekly --now                       # run a schedule regardless of cadence
journal review --due                              # what the timer runs
journal templates | advisors | schedules [--json]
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
  log.txt                  # one line per action: timestamp, schedule, agent, exit code
~/Journal/                 # journal_dir, configurable
  2026/09/2026-09-03.md
  reviews/2026-09-03-weekly.md
```

Defaults are copied into `~/.config/omajournal/` on first run only when the target does not
exist. Updates never overwrite your files.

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
do not pass `--name`). A template with its own frontmatter block provides the day's
frontmatter on the first entry of the day; later entries append only their section.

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
and one `##` section per advisor. A failed agent run writes nothing. Word target precedence:
the advisor's `words`, then the schedule's `words_per_advisor`, then
`reviews.default_words_per_advisor`.

When you run `journal open` and a schedule is overdue, the CLI asks once whether to run it
over the full missed span (`catch_up_on_open = "prompt" | "auto" | "never"`). The timer
does the same without asking. One catch-up run per schedule, never one per missed interval.

## Privacy

Running a review sends the entries in that window to the agent you configured, and
therefore to that agent's provider. Nothing else leaves the machine: there is no telemetry
and no network access other than `git push` (if you enable it) and the agent's own traffic.

`private: true` in a day's frontmatter excludes that whole day from every review, always.
Prompts and agent output are deleted after each run; `log.txt` records only timestamps,
schedule names, the agent name and exit codes.

## Agent adapters

Set `[agent] default` to one of these keys, or add your own `[agents.<name>]` with a
`command` containing `{prompt_file}` and `{output_file}`. The command runs through
`bash -c` in a private scratch directory, so `cwd` is never your journal or a project.

| key | command | verified |
|---|---|---|
| `claude` | `claude -p --output-format text < {prompt_file} > {output_file}` | Live run: a real review note came back correctly sectioned. |
| `codex` | `codex exec - --ephemeral --skip-git-repo-check -o {output_file} < {prompt_file} > /dev/null` | Flags checked against the `codex exec` CLI definition (`-` reads the prompt from stdin, `-o` writes the last message). Not run live. |
| `opencode` | `opencode run < {prompt_file} > {output_file}` | Checked against the `opencode run` source: piped stdin is appended to the message. Its default output starts with a `> agent · model` header line, which lands above the first advisor section and is dropped when sections are extracted. Not run live. |

If you see `_(no output from the agent for this advisor)_` in a note, the agent did not
use the `## <Advisor>` headings the prompt asks for; the raw text is kept under
`## Unstructured output` so nothing is lost.

## Git (opt-in)

```sh
journal git init      # creates a repo in journal_dir if needed, sets git.enabled = true
journal git status
```

With `commit_on_save = true` every editor exit commits as `journal: <date> <template>`;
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

The CLI is bash (about 830 lines in `bin/journal`) plus jq. The spec suggested moving to
Go or Rust past roughly 600 lines. Bash won because Omarchy installs a plugin with a plain
`git clone` and has no build hook, so a compiled binary would have to be committed or built
by the user. The file is split into numbered sections and can be sourced for unit tests. If
it keeps growing, Go is the intended next step; the JSON shapes and file formats are the
contract to preserve.

```sh
tests/run.sh           # unit + integration + manifest checks (about 110 assertions)
tests/run.sh --trace   # also runs the integration suite under strace
```

The `--trace` run resolves every `openat`/`mkdir`/`rename`/`unlink`/`symlink`/`chmod` call
(relative paths resolved against the decoded dirfd or the tracked per-process cwd) and
fails if anything was written outside `~/.config/omajournal`, `~/.local/state/omajournal`
and `journal_dir`, with `journal setup`'s two documented locations as the only allowance.
Last run: clean, 2026-09-03.

`tests/manifest.sh` mirrors the checks in Omarchy's `omarchy-plugin-validate` (required
fields, `schemaVersion` as a number, id charset, no `omarchy.*` namespace, entry point
present and relative, no symlinks) so the manifest can be checked without an Omarchy host.

## License

MIT.
