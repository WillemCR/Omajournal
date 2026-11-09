# Phase 2: current implementation

`Panel.qml` is the `barWidget` entry point. It uses the installed Omarchy UI components
and theme tokens. The original design brief remains in `phase-2-design-brief.md`.

## Implemented

- Today: date, streak, entry count, template capture with an interaction name field,
  mood 1–10, sleep in half-hour steps or typed tenths, and a clearly explained private toggle.
- Existing entries open through `journal edit`, preserving commit-on-exit without adding a section.
- Reviews: schedules, due state, elapsed time and agent, latest outcomes including coverage
  warnings, past notes, selectable plain-text advisor sections and an open-in-editor action.
- Settings: advisor toggles, catch-up mode and notifications; current agent/editor are shown.
- Keyboard: Tab/Shift+Tab through controls, Enter/Space to activate, Escape back/close,
  n/r/s shortcuts on the panel background, Ctrl+Left/Right between bar panels.
- Narrow panels stack the Today columns. Template cells reserve space for readable names.

## Data and processes

Files remain the source of truth. Short CLI actions are observed for exit status and stderr;
errors stay visible across polling. Reviews run detached and survive shell reloads.
`journal status --json` exposes running markers and one persisted result per schedule,
including reviews started by the timer or another monitor. A per-schedule flock prevents
simultaneous reviews from overwriting notes or running markers.

Status polls every minute while idle and every two seconds while open or reviewing.
Templates and view-specific lists are only read while open. A watcher on the CLI's configured
state log prompts earlier refreshes. Editor changes outside the CLI are picked up by polling.

Review previews use plain text intentionally: no custom Markdown parser and no remote image
loading. Full notes open in the configured editor. The UI does not assert that the timer is
enabled merely because its shipped schedule is 09:00.

## Verification

`tests/run.sh` checks the CLI, file formats and manifest. `bash tests/panel.sh` uses the real
Quickshell/Omarchy components in a temporary offscreen profile, exercising capture,
keyboard controls, errors and review previews. The desktop layer-surface window uses a
test stand-in, so the check cannot take desktop focus and does not cover that window.
It saves a screenshot in `tests/.tmp/`.
The panel regression also exercises failed CLI startup followed by successful retry,
checking that errors remain visible and each process attempt completes exactly once.
`tests/run.sh --trace` additionally audits filesystem writes. Evaluation-run artifacts under
`eval/runs/` are excluded from the manifest's source-tree symlink check.

On 2026-11-09, an isolated profile using the real Wayland layer surface passed the
`r`/`s` view shortcuts and Escape back/close checks. An unlocked follow-up also passed
mood and sleep keyboard controls, blank-name rejection, named capture, keyboard focus
across all three monitors, and capture handing off to Omawrite on the isolated file.
Rapid close/reopen remains intermittent in testing: an eight-open run passed at a
250 ms settling interval, but another run missed a key. That behavior is not fixed or
accepted as passing. Separate synthetic review checks confirmed detached completion,
duplicate locking and persisted failure status without invoking a real journal agent.
An additional isolated offscreen probe passed 64 close/reopen cycles with 0, 20, 80
and 250 ms delays, checking both shortcuts and item focus. This does not establish
native compositor focus: the earlier probe recreated its synthetic keyboard for
each key, so input delivery still needs to be distinguished from panel behavior.

## Remaining work

- History/calendar and person/template filters in the panel.
- Editing advisor prompts and general settings from the panel, configured-agent selection,
  actual systemd timer status and git status.
- An explicit catch-up offer covering the full missed span. Current panel run buttons use
  `review <schedule> --now`, which uses the schedule's normal window.
- In-panel cancellation remains outside Phase 2; the CLI timeout bounds agent runs.
