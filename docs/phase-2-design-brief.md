# omajournal Phase 2: panel and GUI design brief

Input for Claude Design. Goal: prototypes of the Omarchy shell panel for omajournal, so the
finer interaction details can be settled before any QML is written. Everything below is
either a fact about the shipped CLI (Phase 1, merged 2026-09-03) or a fact about the Omarchy
4 shell the panel has to live in. Open questions are marked as such.

## 1. What omajournal is

A local-first journal for Omarchy 4. One Markdown file per day under `~/Journal`, written in
Omawrite. "Advisors" are editable prompt files (Critic, Coach, Patterns, Summary).
"Schedules" bundle advisors with a window and a cadence (`weekly`: 7-day window every 7
days; `checkin`: 5-day window every 2 days). A systemd timer runs due reviews at 09:00 with
the user's own coding agent (Claude Code, Codex or OpenCode). The result is a review note
under `~/Journal/reviews/`.

Phase 1 is a bash CLI called `journal`. It is finished, tested, and installed. Phase 2 adds
the shell panel. It replaces the user's current daily-notes setup (Obsidian + Palace), so
it must be good enough to live on a hotkey every day.

## 2. Rules the panel inherits

These are not negotiable and should shape every screen.

- **Files are the source of truth.** The panel reads and writes through the CLI. It keeps no
  state the CLI cannot rebuild from disk.
- **The panel never launches an agent itself.** It calls `journal review <name> --now` and
  shows the outcome. Privacy handling (private days, no prompt logging) stays in the CLI.
- **Writing happens in Omawrite, not in the panel.** The hotkey already opens today's file
  in the editor. The panel's job is capture shortcuts, status, review, history. It is not a
  text editor.
- **Every panel action maps to one CLI call.** Anything the panel can do must be
  reproducible from a terminal for debugging.
- **The tool never edits Hyprland config.** It prints the bind line; the user pastes it.
- **Privacy is visible.** A day marked `private: true` is excluded from every review. The UI
  must show that state clearly and make toggling it a deliberate act.

## 3. Who uses it and when

Single user, developer, keyboard-first, on a laptop with up to three monitors. Moments:

1. **Morning.** Hotkey, write the daily entry in Omawrite. Panel may show mood and sleep
   capture, streak, and whether a review is due.
2. **Quick capture during the day.** "Log an interaction with Sanne", "dump a rant",
   "note a decision". Pick a template, optionally a name, land in the editor at the new
   section. Two keystrokes plus typing the name.
3. **Review due.** The panel or bar shows a due badge. One action runs it; the run can
   take up to ten minutes; the result opens as a note.
4. **Reading a review.** Advisor sections, one per advisor, in order. Navigate between
   past reviews.
5. **Looking back.** Which days have entries, who was mentioned, mood over time, read a
   past day.
6. **Settings.** Enable or disable advisors, pick the default agent, change the editor or
   journal directory, check the timer.

## 4. Platform constraints (Omarchy 4 "Quattro" shell)

The shell is Quickshell (QML, Qt 6.11). Plugins are directories with a `manifest.json`.

**Plugin kinds available**

| Kind | What it is | Fit for omajournal |
|---|---|---|
| `bar-widget` | A pill in the status bar that owns a popout panel anchored under it (Weather, Network, Power, Audio all work this way) | Primary candidate: pill shows a glyph plus a due badge; popout is the panel |
| `panel` | A standalone floating panel summoned from a hotkey or script: `omarchy-shell shell summon <id> '<json>'` | Alternative if the bar pill is not wanted |
| `overlay` | Fullscreen picker (emoji picker, clipboard manager, image picker) | Could suit "pick a template" or "pick a day" |
| `menu` | The Omarchy command menu | Not ours |
| `service` | Invisible background QML | Already shipped as a no-op |

A plugin can declare several kinds. Weather is one plugin with `bar-widget` only, and its
panel is loaded by the widget. Open question 1 below is which combination to use.

**Visual system.** The shell has one theme singleton and a token scale. Prototypes should
use these, not invent a palette.

- Colours: `foreground`, `background`, `accent`, `urgent`, `muted`. Popups get
  `popups.background`, `popups.text`, `popups.border` (border defaults to accent). Themes
  are user-selectable and mostly dark and monochrome; the accent is often the same as the
  foreground. Design for a near-monochrome UI where hierarchy comes from alpha, weight and
  spacing, not hue. `urgent` is the only guaranteed contrasting colour, used for "due" and
  errors.
- Fills: normal 4% alpha, hover 8%, selected 18%, pressed 22%, selection 35%. Borders 40%
  alpha normal, 100% selected.
- Corner radius: 0 by default (themes may set it). Do not rely on rounded corners.
- Font: the theme font (a Nerd Font, monospace-leaning). Scale in px: caption 10, body-small
  11, body 12, subtitle 13, title 14, heading 16, display 24, display-large 28.
- Spacing tokens in px: xxs 2, xs 3, sm 4, md 6, lg 8, xl 10, xxl 12, xxxl 14, huge 18.
  Control height 28, popup row height 28, control padding 10x6, dropdown width 240.
- Icons are Nerd Font glyphs, not SVG sets.

**Behaviour.**

- Popout panels close on focus loss and on Escape. Left and right arrow keys switch between
  neighbouring bar-widget panels. Keyboard navigation is expected everywhere.
- Panels are small. Bar popouts are typically 300 to 420 px wide and under 500 px tall.
  A journal panel may justify being larger, but it competes with a full editor window and
  should not try to be one.
- No Markdown renderer in QML. Review notes and entries are Markdown. Either render a
  limited subset (headings, paragraphs, bold, lists) or show plain text and offer "open in
  Omawrite".
- Multi-monitor: the bar and its popouts exist on each monitor. State must be shared.
- Plugin hot-reload: any file write under the plugin directory reloads the shell. Not a
  design concern, but explains why the panel keeps state on disk, never in memory only.

## 5. Data the CLI provides today

All commands take `--json`. Shapes are documented in `docs/json.md` and tested.

| Data | Command | Shape |
|---|---|---|
| Templates | `journal templates --json` | `[{name, file, has_frontmatter}]`. Shipped: blessing, daily, decision, interaction, note, rant, reminder, retro, task. The list is whatever files exist. |
| New entry | `journal open --template T [--name N]` | Prints the file path, launches Omawrite, blocks until it closes |
| Entries in a range | `journal list [--from D] [--to D] [--with NAME] [--template T] --json` | `[{date, time, template, with, file, private, body}]` |
| One day | `journal show DATE --json` | `{date, file, frontmatter:{date, mood, sleep, private,...}, entries:[...]}` |
| Schedules | `journal schedules --json` | `[{name, enabled, window_days, cadence_days, advisors, words_per_advisor, last_run, due, next_due, file}]` |
| Advisors | `journal advisors --json` | `[{id, name, enabled, words, file}]` |
| Run a review | `journal review NAME --now` | Prints note path. Exit 0 ok, 1 agent failed, 2 refused (no entries in window) |
| Settings | `journal config get KEY` / `set KEY VALUE` | Keys: `journal_dir`, `editor`, `default_template`, `language`, `git.enabled`, `git.push`, `reviews.notify`, `reviews.min_coverage`, `reviews.catch_up_on_open` (prompt, auto, never), `reviews.default_words_per_advisor`, `agent.default` (claude, codex, opencode, or user-defined) |
| Log | `~/.local/state/omajournal/log.txt` | One line per action: timestamp, action, schedule, agent, exit code |

Entry frontmatter per day: `date`, optional `mood` (1 to 10), optional `sleep` (hours),
`private` (true or false). Entry headings are `## HH:MM template [@Name]`.

Review note frontmatter: `schedule`, `window_start`, `window_end`, `advisors`,
`generated_at`, then one `## AdvisorName` section per advisor.

## 6. CLI additions planned for Phase 2

The panel may assume these will exist. They are listed in `docs/phase-2-notes.md`.

1. `journal status --json`: one call for the panel to poll. `{today:{file, entries, private,
   mood, sleep}, streak_days, due:[schedule names], running:[schedule names],
   last_review:{schedule, file, generated_at}}`.
2. `journal open --detach`: returns immediately, commits when the editor exits.
3. A running marker while an agent works, surfaced in `status`.
4. `journal reviews list --json` and `journal reviews show FILE --json` returning
   frontmatter plus `[{advisor, body}]`.
5. `journal set-fm DATE KEY VALUE` to set mood, sleep or private without opening the editor.
6. `journal advisors enable|disable ID`.

## 7. Features to design

Priority: **must** ships with Phase 2, **should** if the design is clean, **later** is
parked.

**Bar presence (must)**

- Pill with a journal glyph. States: idle, entry written today, review due (urgent
  colour), review running (spinner or pulse), review failed.
- Click or hotkey opens the panel. Middle click or a modifier could go straight to
  "open today" but that is already a Hyprland bind, so probably not.

**Today (must)**

- Today's date, streak count, number of entries so far.
- Template grid or list for quick capture. Interaction needs a name; design the inline
  name field. Selecting a template opens Omawrite and the panel closes.
- Mood (1 to 10) and sleep (hours, half steps) capture without opening the editor.
- Private toggle for today, with a one-line explanation of what it does.
- List of today's entries (time, template, name) that opens the file in Omawrite.

**Reviews (must)**

- One row per schedule: name, window and cadence in words ("last 7 days, every week"),
  last run, next due, due badge, run button.
- Running state: which schedule, elapsed time, agent name, cancel is not available in
  Phase 2 (the CLI has a 10-minute timeout).
- Outcome: success opens or previews the note; "refused" explains that the window has no
  entries; failure shows the exit code and points at the log.
- Coverage warning surfaced the same way the CLI prints it ("entries on 3 of 7 days").
- Reading a note: frontmatter as a header line, advisor sections navigable (tabs, or a
  scroll with a section index). Open in Omawrite always available.
- Past reviews: list by date and schedule.

**History (should)**

- Calendar or strip of days for the current window and recent weeks: has entry, private,
  empty. Click opens the day.
- Filter by person (`--with`) and by template.
- Mood and sleep sparkline over the last 30 days. Small, secondary.

**Settings (should)**

- Advisors: enable or disable, show word target. Editing the prompt text opens the file in
  Omawrite.
- Agent: pick among configured adapters. Show the command for the selected one read-only.
- Editor, journal directory, default template, language.
- Timer: enabled or not, next run, with the two systemctl commands shown for copy.
- Catch-up mode: prompt, auto, never, with a sentence each.
- Git: enabled, push mode, remote present or not.

**Catch-up (should)**

- When a schedule is overdue and the panel opens, offer to run it over the full missed span
  once. Mirrors the CLI's prompt mode. Must be dismissible and must not nag more than
  once a day.

**Later**

- Search across entries.
- Editing entries inline.
- Multiple journals.
- Charts beyond a sparkline.

## 8. Open design questions

These are the decisions the prototypes should help settle. Give each a recommendation.

1. **Kind.** Bar widget with popout, or standalone summoned panel, or both? The hotkey
   already opens the editor, so the panel is about status, capture shortcuts and reviews.
   Does it earn a permanent pill in the bar?
2. **Review text.** Render Markdown inside the panel, or show a short preview and open the
   note in Omawrite? Rendering means a custom QML Markdown subset. Opening keeps the
   "no editor in the panel" rule but makes reviews feel external.
3. **How loud is "due".** Bar badge only, or badge plus a line at the top of the panel, or
   badge plus notification (notifications already exist in the CLI)?
4. **Panel size and structure.** One scrollable column with sections, or tabs (Today,
   Reviews, History, Settings), or a narrow popout plus a larger summoned window for
   reading? The bar popout convention is compact; reading a 900-word review in 380 px
   wide is unpleasant.
5. **Quick capture flow.** Template picker as a grid of glyph tiles, a list, or a
   type-to-filter list like the Omarchy menu? Where does the interaction name go?
6. **Mood and sleep input.** Segmented 1 to 10 row, slider, or stepper? Should setting
   mood also create the day file when none exists yet?
7. **Private toggle.** Where it lives and how it is confirmed, so it is neither buried
   nor accidental.
8. **Streak definition.** Consecutive days with any entry? Private days count? Reviews
   do not count.

## 9. Prototype deliverables

Artboards, dark theme, using the token scale above. Suggested set:

1. Bar pill in its five states, at bar height 28 px, with the popout anchor.
2. Panel, Today view, with entries present. And the empty state for a fresh day.
3. Quick capture: template picker plus the interaction name field, both states.
4. Reviews view: nothing due, one due, one running, one failed.
5. Review note reading view, both options from question 2 side by side.
6. History view with the day strip and a person filter applied.
7. Settings view.
8. Catch-up prompt as it appears on open.
9. One alternative layout answering question 4 (tabs versus single column versus popout
   plus window).

Keep copy terse and factual, in the voice of the CLI: "weekly: last run 3 Sep, next due
10 Sep", "no entries between 28 Aug and 3 Sep, nothing to review". No exclamation marks,
no encouragement strings; the advisors do the talking in the notes.

## 10. Reference material in the repo

- `README.md`: user-facing description of Phase 1.
- `docs/json.md`: exact JSON shapes.
- `docs/phase-2-notes.md`: CLI gaps and the original design questions.
- `docs/design-review.md`: reasoning behind Phase 1 choices.
- `defaults/templates/*.md` and `defaults/advisors/*.md`: the shipped content, useful for
  realistic prototype copy.
- Omarchy shell source on the host: `/usr/share/omarchy/shell/plugins/panels/weather/`
  is the cleanest example of a bar widget with a popout panel;
  `/usr/share/omarchy/shell/Commons/Style.qml` and `Color.qml` hold the tokens.
