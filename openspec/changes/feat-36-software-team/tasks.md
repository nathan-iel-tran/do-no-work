## How to run these work packages
- `design.md` is the contract: names, paths, config keys, record formats, exit codes. A WP that must change one edits `design.md` and the spec delta in its own PR and says so.
- Order: WP1 first (the shared lib every script sources). Then WP2-WP7 run in parallel, each in its own worktree and branch off `main` after WP1 merges. WP8 runs last.
- Each WP owns only the files listed under it. Do not edit another WP's files; shared files (`tests/help_flags_test.sh`, docs, `changelog.d/`, `TODO.md`, `PLAN.md`) belong to WP8.
- Every WP: tests first (red), then code (green), `bash tests/<suite>_test.sh`, `./tests/run-all.sh --only 'team_*'`, `bash tests/portability_test.sh`, `./scripts/public-safety-check.sh`. Bash 3.2 + BSD tools; `#!/bin/bash`; no `timeout`, `flock`, `readarray`, `sed -i` without a suffix, or GNU-only flags. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR`, `TEAM_STATE_DIR` and fake `gh` / `claude` / `systemctl` / `launchctl` on `PATH`; never the real home and never the network.
- WP2-WP7 PRs carry no changelog fragment; WP8 adds `changelog.d/feat-36.md` once. Each WP PR ticks its own boxes here.

## WP1. Shared lib and config template
Files: `bin/team-lib.sh`, `examples/team/config.json`, `examples/team/chief.md`, `examples/team/lessons/README.md`, `tests/team_lib_test.sh`. Depends on: nothing.
- [x] 1.1 Test `team_config_load`: defaults applied, unknown key, wrong types, empty `owners`, missing `engine_repo`, bad JSON, missing file (exit 2 with `team: config:` and a pointer to `examples/team/`)
- [x] 1.2 Test `team_repo_allowed`: `owner/*` and exact matches, case-insensitive, `deny_repos`, `engine_repo` under an allowed glob, config repo origin (https and ssh URL forms) denied
- [x] 1.3 Test `team_lock_acquire`/`release`: second acquire fails, stale lock (old, dead pid) replaced, live lock kept
- [x] 1.4 Test `team_fence`/`team_fenced_file` (fence random per call, collision refused) and `team_record` (atomic update, creates file), `team_expand_path`, `team_today` with `TEAM_TODAY`
- [x] 1.5 Implement `bin/team-lib.sh` to the design's function table (not executable; sourced)
- [x] 1.6 `examples/team/` with placeholder values only (`example-owner`), `chief.md` showing the shape of personal instructions, `lessons/README.md` with the lesson frontmatter format; a test asserts `examples/team/config.json` passes `team_config_load`

## WP2. Dispatcher
Files: `bin/team-dispatch`, `tests/team_dispatch_test.sh`. Depends on: WP1.
- [x] 2.1 Fake `gh` covering `search issues`, `api .../events`, `issue edit`, `issue view`, `issue comment`, `pr view`, `pr diff`, `pr comment`, `label create`, `repo clone`, `api .../contents` (records argv per call); fake `claude` that writes a chosen `result.json`, exits with a chosen code, or sleeps
- [x] 2.2 Tests, trust: outsider actor skipped; allowed actor claimed; re-labelled by outsider skipped; events API error skipped; `epic`, `claimed:eng`, `needs-human` skipped; denied and engine repos skipped
- [x] 2.3 Tests, claims and lock: overlapping tick exits 3; concurrency cap; failed claim edit skips; handoff resumed first in the same worktree; `--dry-run` writes nothing and edits no label; `--once` still actor-checks
- [x] 2.4 Tests, run: `claude` argv has `-p --agent eng --permission-mode dontAsk --allowedTools ... --settings <file>`; settings deny list and budget hook present; prompt argv never contains issue-body text; fence collision fails without a run; `DNW_TEAM_ROLE=eng` set; `.claude/team/` excluded from git
- [x] 2.5 Tests, finalise: pr with Lessons, pr without Lessons, handoff with and without `HANDOFF.md`, blocked, crash with no result, timeout kill; `needs-human` + comment on failed/blocked; `ready` never re-added
- [x] 2.6 Tests, review: repo with `review.yml` caller runs no reviewer; repo without runs `claude -p --agent reviewer` once and posts one comment; no label calls in either
- [x] 2.7 Tests, `--gc`: closed issue / merged PR worktree removed via a fake `safe-worktree-remove`, record dropped; open one kept
- [x] 2.8 Implement `bin/team-dispatch` (`--help` prints usage); functions under 50 lines

## WP3. Agent definitions
Files: `claude/agents/chief.md`, `claude/agents/eng.md`, `claude/agents/librarian.md`, `tests/team_agents_test.sh`. Depends on: nothing (follows the design's protocol text).
- [x] 3.1 Test: each file has frontmatter `name`, `description`, `tools`; `eng.md` has `memory: user`, `model:`, and mentions `## Lessons`, `.claude/team/result.json`, `HANDOFF.md`, `untrusted`, and forbids merge and labels; `chief.md` mentions `ready`, `epic`, `/clear`, `team-status` and has no `memory:`; `librarian.md` tools exclude `Bash` and mention `last_verified`, `stale: true`, never delete, `.librarian-result.json`
- [x] 3.2 Test: no file names a personal path, host or repo (run `public-safety-check.sh` over them)
- [x] 3.3 Write the three agent files to the design's sections "Engineer protocol", "Chief", "Librarian"

## WP4. Hooks and settings wiring
Files: `claude/hooks/team-chief-context.sh`, `claude/hooks/team-context-budget.sh`, `claude/settings.example.json`, `tests/team_hooks_test.sh`. Depends on: WP1.
- [x] 4.1 Tests, chief hook: no output without `agent_type: chief` / `DNW_TEAM_ROLE=chief`; with it, context has config summary, `chief.md`, memory index, today's daily-log section ("no entry today" when absent), board lines for allowed repos only; slow fake `gh` (sleep 10) gives `board unavailable` within ~5 s; missing config names `examples/team/`; always exit 0; output is valid SessionStart JSON
- [x] 4.2 Tests, budget hook: silent without `DNW_TEAM_ROLE=eng`; silent under ratio; one warning at or over ratio then silent (marker file); unreadable transcript → silent, exit 0; reads ratio and window from config
- [x] 4.3 Test: `settings.example.json` has the SessionStart `startup|clear|compact` entry for `team-chief-context.sh` and no `team-context-budget.sh` entry; JSON still parses
- [x] 4.4 Implement both hooks and the settings entry

## WP5. Librarian
Files: `bin/team-librarian`, `tests/team_librarian_test.sh`. Depends on: WP1.
- [x] 5.1 Fake `gh search prs` with bodies (with and without `## Lessons`, PRs in denied repos); config dir is a git repo with a bare local remote; fake `claude` writes lesson files and `.librarian-result.json`
- [x] 5.2 Tests: night with lessons → one commit with the exact summary message, pushed to the bare remote, no `--force` in any git argv (wrap git to log argv); input file fenced, denied repos' lessons excluded; night without lessons → no commit, daily-log line; agent writes outside `lessons/` → exit 1, nothing committed; dirty config repo → exit 1 before the agent; rebase conflict (remote moved with a conflicting lesson) → rebase aborted, commit kept local, notify called, exit 1; `reindex_command` run only when set; daily-log section created when absent; `--dry-run` writes nothing
- [x] 5.3 Implement `bin/team-librarian` (`--help`)
- [x] 5.4 Tests then code: `--date` defaults to yesterday in the local timezone (month, year and leap boundaries, `TZ`); explicit `--date` overrides and must be a real date
- [x] 5.5 Tests then code: deterministic stale pass every night (with or without lessons) flags `last_verified` older than `stale_after_days`, never deletes, same commit and summary; unusable lesson files stop the night before any edit

## WP6. Status and scheduler
Files: `bin/team-status`, `bin/team-schedule`, `tests/team_status_test.sh`, `tests/team_schedule_test.sh`. Depends on: WP1.
- [x] 6.1 Tests, status: ordering (running, handoff, blocked, failed, last 10 pr), `--all`, `--json` with `alive`, missing state dir exit 2, fake `gh` and `claude` that fail the test if invoked
- [x] 6.2 Tests, schedule `print` for `systemd`, `launchd`, `cron`: intervals from config, `TEAM_CONFIG_DIR` in each unit, `OnCalendar=*-*-* 02:30:00`, `Persistent=true`; `auto` picks launchd on a faked `uname` Darwin, systemd when fake `systemctl --user` answers, else cron
- [x] 6.3 Tests, schedule `install`/`remove`/`status`: systemd writes four units under `~/.config/systemd/user`, calls `daemon-reload` and `enable --now`, prints the linger hint when fake `loginctl` says no; launchd writes two plists and calls `bootstrap`/`bootout`; cron install only prints; rerun is idempotent
- [x] 6.4 Implement both scripts (`--help`); unit templates as heredocs in `team-schedule`

## WP7. Guard files in dnw-apply
Files: `bin/dnw-apply`, `tests/apply_test.sh`. Depends on: nothing (paths fixed by the design).
- [x] 7.1 Test: a change to `bin/team-dispatch`, `bin/team-lib.sh` or `claude/agents/eng.md` after a recorded apply writes an audit line and sends the message; a change to `bin/team-status` does not
- [x] 7.2 Add the three paths to `GUARD_FILES`

## WP8. Integration, docs and release notes
Files: `tests/help_flags_test.sh`, `docs/team.md`, `docs/REFERENCE.md`, `docs/scripts.md`, `docs/hooks.md`, `docs/config.md`, `docs/operations.md`, `docs/install.md`, `README.md`, `changelog.d/feat-36.md`, `TODO.md`, `PLAN.md`, this `tasks.md`. Depends on: WP1-WP7 merged.
- [x] 8.1 `tests/help_flags_test.sh`: `--help` exits 0 with usage for `team-dispatch`, `team-librarian`, `team-status`, `team-schedule`
- [x] 8.2 `docs/scripts.md` cards for the four scripts and `team-lib.sh`; `docs/hooks.md` cards for both hooks; `docs/config.md` for `$TEAM_CONFIG_DIR/config.json` keys and `examples/team/`; `docs/REFERENCE.md` rows; agents listed where agents are catalogued
- [x] 8.3 `docs/team.md` (the full guide) and a short `docs/operations.md` "Software team" section pointing to it: roles, issue labels (`ready`, `claimed:eng`, `needs-human`, `epic`), the trust model, `team-status`, `--gc`, handoffs, lessons; durable auth with `claude setup-token` set up by hand; systemd primary (`team-schedule install`, `loginctl enable-linger`), launchd secondary, moving hosts by editing `scheduler`
- [x] 8.4 `docs/install.md`: setting up the private config dir from `examples/team/`; `README.md` one short section linking to operations
- [x] 8.5 `changelog.d/feat-36.md` (one line), `TODO.md` follow-ups (team-flow diagram, multi-host claims), `PLAN.md` Current State
- [x] 8.6 `team_fenced_file` returns `TEAM_EXIT_FENCE_COLLISION` (4) and `team-dispatch` branches on that code, not on stderr text; `tests/team_lib_test.sh` updated
- [x] 8.7 `librarian.md` drops the age-based staleness step and always writes `last_verified` on files it writes or touches; the librarian prompt no longer carries `stale_after_days`; `tests/team_agents_test.sh` and `tests/team_librarian_test.sh` updated
- [x] 8.8 `install.sh` no longer marks the sourced `bin/*.sh` libraries executable in the checkout (it flipped tracked `bin/team-lib.sh` from 644 to 755); `tests/install_test.sh` asserts that and that `~/.local/bin/team-lib.sh` is installed and sourceable in both modes
- [x] 8.9 `tests/docs_links_test.sh`, `./tests/run-all.sh`, `./scripts/changelog.sh check`, `./scripts/public-safety-check.sh`, `openspec validate feat-36-software-team --strict`, `openspec validate --all --strict`
- [x] 8.10 `team-dispatch` binds the `ready` approval to the issue text: skips an issue whose body (GraphQL `lastEditedAt`) or title (`renamed` event) changed at or after the trusted label or whose edit time cannot be read, and writes the engineer file from the text it checked; `tests/team_dispatch_test.sh`, design, spec scenarios and `docs/team.md` updated
- [x] 8.11 `team-dispatch` keeps the approved title and body per run (`runs/<key>.approved`) and resumes a handoff from it, never from a re-read; an issue edited since is not resumed (record `blocked`, `needs-human`, one comment; `--dry-run` only logs), a failed read leaves the handoff for the next tick, `--gc` drops the file; `tests/team_dispatch_test.sh`, design, spec scenarios, `docs/team.md` and `docs/scripts.md` updated
