## Why
feat-50 adds engineer roles through a `roles` registry in the team config, but every new role is written by hand, and when an unattended bot fails the same way again and again the owner debugs it by hand too (three engineer runs failed "no result file" because Claude Code denied a write under the worktree's protected `.claude/` dir). The owner wants one bot that builds new bots and repairs failing ones, and always hands the result to a human.

## What Changes
- New `bin/team-mechanic build "<description>"`: refuses a description asking for a forbidden grant, drafts a new engineer role (agent file, roles registry example, OpenSpec change, tests) with `claude -p --agent mechanic` in a fresh worktree on branch `role-<name>`, checks the result as code, runs the suite, and opens an owner-merge-only PR labelled `needs-human` by the script.
- New `bin/team-mechanic repair [--recent | <run key>]`: groups recent failed or blocked runs by reason, has the mechanic diagnose the largest class from fenced run records and logs, and either opens a fix PR with a failing test committed first, or, when the cause is outside the repo, writes a report and DMs the owner. Always labelled `needs-human` by the script, owner-merge-only.
- New `claude/agents/mechanic.md` and `claude/hooks/team-mechanic-write-guard.sh`: reads confined to the worktree; writes confined per mode (build: `claude/agents/<role>.md`, `examples/team/roles/<role>.json`, `openspec/changes/feat-<role>-role/` and new files under `tests/` and `docs/`; repair: `bin/`, `claude/agents/`, `docs/`, `openspec/changes/`, `tests/`, `changelog.d/`, `TODO.md`); never `claude/hooks/`, `.github/`, settings files or the private config; Bash confined to `openspec validate`; the script runs the tests in a sandbox.
- No role validator of its own: `team-mechanic build` checks the drafted `roles` entry with feat-50's role checks in `bin/team-lib.sh` (`_TEAM_ROLES_CHECKS`, `DENY_RULES`, the agent-file check).
- The chief may run exactly `team-mechanic build --detach '<text>'` and `team-mechanic repair --detach [--recent|<run key>]` on the owner's yes; `--detach` starts the run in the background, with a lock, and DMs the owner when it ends.
- The sandbox cannot write the worktree's `.git`; host git runs with hooks and fsmonitor off and refuses a tree whose git state changed; a drafted role may not bring `mcp_servers` or tools beyond `eng`'s.

## Impact
- Specs: `software-team` (ADDED requirements).
- Code: `bin/team-mechanic`, `bin/team-lib.sh`, `claude/agents/mechanic.md`, `claude/agents/chief.md`, `claude/hooks/team-mechanic-write-guard.sh`.
- Docs: README, `docs/team.md`, `docs/scripts.md`, `docs/hooks.md`, `docs/skills.md`, `docs/REFERENCE.md`.
- Not done: nothing runs `team-mechanic repair` on its own, and `team-dispatch` does not yet note a failure reason that repeats (feat-48 and fix-43 are editing it); both are TODO follow-ups.
