## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, no comments. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` and a fake `gh`; never the real home or the network.

## 1. Shared label table
- [x] 1.1 Tests: `team_label_spec` for the five labels and an unknown name; the dispatcher creates `claimed:eng`, `question` and `needs-human` with the table's colour and description
- [x] 1.2 Implement `team_label_spec` and `team_label_names`; `ensure_label` reads the table and fails on an unknown name

## 2. Hook creates labels
- [x] 2.1 Tests: missing labels created, existing labels untouched (no `--force`), case-insensitive match, cache skips a second run, expired stamp rechecks, list and create failures surface in the context without a stamp, repo enumeration failure surfaced, dead gh skips the section
- [x] 2.2 Implement `team_labels_ensure` and the `labels` section of the hook
- [x] 2.3 Tests: slow label calls keep the hook under its 15s timeout and still emit config, board and verify sections; unfinished repos reported as not checked this run; slow repo enumeration cut at the budget
- [x] 2.4 Implement the wall-clock budget (default 5s, `TEAM_LABELS_BUDGET`), per-repo parallel batches of 10, every gh call capped by the remaining budget, enumeration under the same cap, at most 8 problem lines

- [x] 2.5 Tests: three slow wildcard owners and an everything-slow `gh` stay under the 15s timeout and still emit `chief.md`, config and the board; `TEAM_CHIEF_HOOK_DEADLINE` shortens the budget
- [x] 2.6 Implement the hook-wide deadline in `team_gh_timed` (per-call cap is the smaller of its limit and the time left; under one second left refuses the call) and make the labels budget part of it
- [x] 2.7 Tests: a search server that accepts and never answers, with slow `gh`, keeps the hook under 14s and emits valid JSON; no time left skips the probe with `not checked this run`
- [x] 2.8 Put the knowledge probe under the deadline and default the deadline to 11s

## 3. Chief prompt
- [x] 3.1 Tests: `## Assumptions` in the body template, default from patterns, notes and search, assumptions told in one line, ask-first exceptions, someone else's issue still needs the owner, `ready` never on an epic, the no-ask default scoped to issues the chief writes with the carve-out text
- [x] 3.2 Rewrite the chief prompt rules

## 4. Docs and records
- [x] 4.1 `docs/team.md`, `docs/hooks.md`, `docs/REFERENCE.md`, changelog fragment, TODO and PLAN
- [ ] 4.2 Follow-up, not in this change: share one repo enumeration between `labels` and `verify coverage`
