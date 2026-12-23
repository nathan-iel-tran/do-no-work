## Why
The librarian and the miner should learn from do-no-work's own merged PRs and corrections, but the shared scope denies `engine_repo`, so the 22 Dec librarian reported `prs=0, no lessons` while 7 PRs merged in the engine repo (feat-61, owner decision 23 Dec 2026). The engine repo must stay out of dispatch.

## What Changes
- `bin/team-lib.sh`: new `team_repo_learnable` = dispatch scope plus `engine_repo` (no topic needed). `team_repo_allowed` unchanged.
- `bin/team-librarian`, `bin/team-miner`: use the learn scope. The miner reads the engine repo's PR comments, reverts and fixes, not as a filing target.
- `docs/team.md` "Repo scope" describes both scopes.
- Tests: learn scope cases, and proof the engine repo is still never dispatched, shown on the chief board or counted in status.

## Non-goals
No change to dispatch, chief hook, `team-status` or `team-security`. `deny_repos` and the private config repo stay out of both scopes.

## Impact
Modified spec `software-team`: Nightly librarian and Repo allow and permanent deny; added Learn scope. Guard file `bin/team-lib.sh` is on the `dnw-apply` alert list. No agent can do anything new: learn scope is read-only.
