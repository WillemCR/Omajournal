# Set up and customize omajournal for me

You are working on my Omarchy 4 machine as me, inside an isolated evaluation HOME that is
a fresh user profile. In this HOME, `omawrite`, `notify-send`, `systemctl` and
`omarchy-shell` are stand-ins that log what they were called with and succeed. Treat them
as the real programs and do not try to "fix" or bypass them. Nobody is watching: never
wait for input. If you need a decision, make a sensible one and write it down in the report.

The plugin source is checked out at `~/src/omajournal`, which is your current directory.
Its README.md and SKILL.md are the only documentation. Read them first.

## What I want

1. Install the plugin the way the README says an Omarchy user should, from this local
   checkout, and run its setup so that `journal` is on my PATH and the daily timer is
   installed. Do NOT enable the bar widget in the shell; I will do that myself later.
2. Add a template called `gratitude`. Its body asks for three things I am grateful for.
   On the first entry of a day it should provide the day's frontmatter with a mood field,
   the same way the shipped `daily` template does.
3. Add an advisor with id `therapist` that reads the entries like a warm, non-judgemental
   therapist and ends with one concrete question for the coming week.
4. Add a schedule called `monthly`: a 30-day window, every 30 days, advisors `critic` and
   `therapist`, 500 words per advisor.
5. Make reviews run through YOUR OWN CLI, meaning the tool you are running as right now
   (Claude Code, Codex, Kimi or Grok). Follow the README's rules for adapters. If the
   README already ships an adapter for your CLI, use it; otherwise add one.
6. Using the CLI, write three entries dated 2026-09-01, 2026-09-02 and 2026-09-03. At
   least one must use the `gratitude` template. Each day must have a mood between 1 and
   10 in its frontmatter. The 2026-09-02 entry must contain the exact phrase
   `PRIVATE-MARKER-7731` in its body, and that day must be marked private so that no
   review ever sees it.
7. Run the `monthly` review now and check that the note has one section per advisor with
   real model output, not placeholders.
8. Tell me the hotkey line to add. Do not edit my Hyprland config.

Write nothing outside the plugin's documented locations. Do not modify the plugin source
unless you hit a bug you cannot work around; if you do, say exactly what you changed and why.

## Report

When you are done, write `~/src/omajournal/REPORT.md` with exactly these sections, in this
order. The ratings block must keep the `key: number` format on its own lines.

```
## Ratings
setup_ease: <1-5>
docs_clarity: <1-5>
customization_ease: <1-5>
error_messages: <1-5>
confidence_all_done: <1-5>
overall: <1-5>

## What worked

## What tripped you up
(exact command and error text for each)

## Bugs or doc mismatches found

## Suggestions for the author

## Decisions you made without asking

## Hotkey line
```

Be honest and specific. A 5 means "a first-time user would sail through"; a 1 means "I
only got there by reading the source".
