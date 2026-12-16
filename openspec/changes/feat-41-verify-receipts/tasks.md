## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no `timeout`, `setsid`, `flock` or GNU-only flags. Functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, no comments. Tests use a throwaway `HOME`, repo, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with a fake `gh` on `PATH`; never the real home, never the network.
- Public repo: placeholders only (`o/app`, `alice`), nothing personal.
- Do not touch `scripts/claude-review-*`, `.github/workflows/*`, the guard hooks or `tests/run-all.sh` (the review-policy receipt rule is a separate follow-up after feat-40). Keep edits to `bin/team-lib.sh` outside the scope functions (they are called, not changed).

## 1. The runner
Files: `tests/verify_test.sh`, `bin/dnw-verify`.
- [x] 1.1 Fixture helpers: a throwaway git repo and a fake `verify-app` skill whose four scripts are driven by files in the repo (fail a step, sleep, delete the evidence in cleanup, drop a step)
- [x] 1.2 Tests, discovery: `--check` with and without a skill, a directory without `SKILL.md`, several skills with and without `--skill`, outside a git repo, no `--feature`, usage and `--help`
- [x] 1.3 Tests, no skill: stderr `no verify skill`, exit 3, no receipt directory
- [x] 1.4 Tests, passing run: step order, receipt fields (feature, commit, dirty, skill, steps, evidence, `overall_exit`, `result`), repo-relative paths, the summary on stdout, awkward feature text, dirty tree
- [x] 1.5 Tests, honest failures: failing doctor (drives `not-run`, cleanup runs), failing drive, failing launch, missing cleanup, missing drive, non-executable script (126), timeout kills the child, evidence step failure
- [x] 1.6 Tests, evidence: new entries copied before cleanup and kept when cleanup deletes the originals, `.state/` never copied, earlier runs not claimed, step logs kept
- [x] 1.7 Tests, hygiene: `git status` clean after a run, `info/exclude` holds the path once after two runs, `TERM` during a drive runs cleanup once and writes no receipt
- [x] 1.8 Implement `bin/dnw-verify`; add it to `tests/help_flags_test.sh` and `tests/install_test.sh` (both install modes)

## 2. Engineer and dispatcher
Files: `tests/team_agents_test.sh`, `tests/team_dispatch_test.sh`, `claude/agents/eng.md`, `bin/team-dispatch`.
- [x] 2.1 Tests, allowlist: default list holds `Bash(dnw-verify:*)`, exactly one `dnw-` entry, no entry naming a skill path or script; a custom `eng_allowed_tools` still replaces the default
- [x] 2.2 Tests, agent file: `dnw-verify --check`, `dnw-verify --feature`, `## Proof`, run after the last commit, fix or `blocked`, the no-skill sentence; body still under 120 lines
- [x] 2.3 Implement the default allowlist entry and the `eng.md` step

## 3. Coverage
Files: `tests/team_status_test.sh`, `tests/team_hooks_test.sh`, `tests/team_agents_test.sh`, `bin/team-lib.sh`, `bin/team-status`, `claude/hooks/team-chief-context.sh`, `claude/agents/chief.md`.
- [x] 3.1 Tests, probe: 404 is `without`; `verify-app` with `SKILL.md` is `with`; `verify-app` without `SKILL.md` and a listing with no `verify-*` are `without`; a 502, a non-JSON answer and a 502 on the `SKILL.md` lookup are `unknown`; a bad repo name is refused
- [x] 3.2 Tests, `team-status --coverage`: with, without and unknown counts and order, exit 1 on unknown, deny, engine and foreign repos absent, `owner/*` expanded, listing failure, no config exits 2, `--json` refused, no `gh` without the flag
- [x] 3.3 Tests, chief hook: section lists repos without a skill as candidates, files nothing, is skipped with a note and no extra `gh` call when the board failed, lines clipped, hook exits 0
- [x] 3.4 Tests, `chief.md` mentions the section and that the chief decides
- [x] 3.5 Implement `team_verify_*` at the end of `bin/team-lib.sh`, `--coverage` in `bin/team-status`, the hook section and the `chief.md` line

## 4. Docs, release notes and checks
Files: `docs/REFERENCE.md`, `docs/scripts.md`, `docs/team.md`, `docs/hooks.md`, `docs/skills.md`, `docs/config.md`, `docs/operations.md`, `README.md`, `changelog.d/feat-41.md`, `TODO.md`, `PLAN.md`, this `tasks.md`.
- [x] 4.1 `docs/REFERENCE.md` row and `docs/scripts.md` card for `dnw-verify`; `docs/team.md` section on receipts and coverage; the `team-status`, `team-chief-context`, `eng` and `chief` cards
- [x] 4.2 `changelog.d/feat-41.md` (one line), `TODO.md` follow-ups (review-policy receipt rule after feat-40), `PLAN.md` current
- [x] 4.3 `./tests/run-all.sh`, shellcheck on the changed scripts, `./scripts/public-safety-check.sh`, fleet comment-check, `./scripts/changelog.sh check`, `openspec validate feat-41-verify-receipts --strict`, `openspec validate --all --strict`

## 5. Review fixes
Files: `bin/dnw-verify`, `tests/verify_test.sh`, `docs/team.md`, `docs/scripts.md`, the two spec deltas and `design.md`.
- [x] 5.1 Tests first: evidence names with spaces, glob characters and a leading dash; a leftover file with nothing new; a same-name overwrite; a run with no evidence; a failed move aside; the docs say the grant is not a sandbox
- [x] 5.2 Move earlier evidence aside before launch (into the run's `leftover/`), copy by iterating the glob with no word splitting, record `none` and fail when nothing is there, list `leftover` in the receipt, read drive names with `while read`
- [x] 5.3 Correct the containment claim in `docs/team.md`, the design and the spec: the engineer can author verify scripts and run them through `dnw-verify`, the same trust as `make`, `npm` and `./tests/*`; the runner is not a sandbox
