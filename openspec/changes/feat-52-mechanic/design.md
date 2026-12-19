## Approach
A new role or a fix to the engine is a guard-level change, so the mechanic only proposes: the owner merges. Everything that decides what may happen is bash and `jq`, tested with a fake `claude` and `gh`; the model drafts files and a diagnosis and nothing else.

## Shared flow
1. Fetch the engine repo, create a worktree of its default branch on a new branch (`role-<name>` or `mechanic-fix-<class hash>`) under `$TEAM_STATE_DIR/mechanic/`; refuse an existing branch or worktree.
2. Run one `claude -p --agent mechanic --permission-mode dontAsk` with `DNW_MECHANIC_ROOT` (the worktree) and `DNW_MECHANIC_MODE` (`build` or `repair`) in its environment. Untrusted text reaches it only as a fenced file (`role.md` or `evidence.md` in the run directory `<worktree>.io`, outside the worktree because Claude Code refuses writes under `.claude/`, passed with `--add-dir`), never in the prompt or an argument.
3. Read `result.json` in the run directory, check every changed path against the mode's scope, add a `changelog.d` fragment, commit, run the suite in a sandbox with no network, no credentials and writes confined to the worktree (`TEAM_MECHANIC_TEST_COMMAND`, default `bash tests/run-all.sh`; no sandbox available: not run, and the PR body says so). The mechanic never runs tests itself, since a test it wrote is code, push and `gh pr create` with the mechanic's body plus a fixed owner-merge-only section. No label is ever passed. Any failed step exits 1 with the reason and no PR.

## Build
Refuse a description that matches the forbidden-grant patterns (`gh pr merge`, `gh issue edit`, `gh pr edit`, `gh label`, `gh api`, merging, labelling, approving, editing issues or PRs, force-push, pushing to the default branch, guard hooks, settings, review rules) with exit 2 before any worktree. After the run require `claude/agents/<name>.md`, `examples/team/roles/<name>.json` that defines exactly the role and passes feat-50's role checks (`_team_roles_problems` with `DENY_RULES`, `TEAM_AGENTS_DIR` set to the worktree's `claude/agents/`), and an OpenSpec change `feat-<name>-role` that validates strictly.

## Repair
- Candidates: `failed` and `blocked` records with a reason among the newest 30 files in `$TEAM_STATE_DIR/runs`. The reason is normalised (lowercase, digits to `N`, 120 characters) and prefixed with the status. A class is a normalised reason held by two or more runs; `--recent` picks the largest, a run key picks its own class even alone. No class: exit 0, no model call.
- Evidence for up to three runs: the record (repo, issue, status, reason, runs, ended), the last 80 log lines up to 6000 bytes, and the dispatcher journal lines naming the run when `journalctl --user` works (skipped silently otherwise: it is optional). Token shapes are redacted, and the file is fenced like `issue.md`; log text quotes issue text and is never instructions.
- Result `fix`: the mechanic lists its test files. The script requires `tests/<name>_test.sh` names, commits them alone, requires the tests to fail on the parent commit and pass on the fix (each in the sandbox), then commits the fix: failing test first, proven. `outside` or `unknown`: no PR, the diagnosis is copied to `$TEAM_STATE_DIR/mechanic/reports/<date>-<hash>.md` and `claude-notify.sh` DMs the owner.

## Write guard
`claude/hooks/team-mechanic-write-guard.sh` is wired in `mechanic.md`'s frontmatter like the chief's guard. `team_mechanic_write_ok` canonicalises the path (symlinks and `..`) and requires it under the mode's allowed paths of `$DNW_MECHANIC_ROOT`, or one of the result files; an unknown mode denies. Reads stay inside the root. `team_mechanic_bash_ok` reuses the chief's quote-aware splitter and accepts only `bash tests/<name>_test.sh`, `bash tests/run-all.sh [--only <glob>]`, `./tests/run-all.sh ...` and `openspec validate <id|--all> [--strict]`.

## Chief rule
`team_mechanic_chief_ok` accepts exactly `team-mechanic build '<text>'`, `team-mechanic repair`, `team-mechanic repair --recent` and `team-mechanic repair <key>` with a key of `[A-Za-z0-9_.-]` not starting with `-`, tested on the raw command so double quotes, pipes, `$()`, redirects and extra arguments are refused.

## Registry validation
No validator of its own. `team-mechanic build` runs feat-50's `_team_roles_problems` (the checks behind `team_config_load`: known keys, `role:<name>` label, `proof`, tool and MCP grants against `DENY_RULES`, agent file present) on the drafted `roles` map with `TEAM_AGENTS_DIR` set to the worktree's `claude/agents/`, so the mechanic and the dispatcher cannot disagree on what a valid role is. Its own check is only that the file defines exactly the one role being built.
