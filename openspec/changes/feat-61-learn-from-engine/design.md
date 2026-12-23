## Context
One scope function family in `bin/team-lib.sh` (`team_repo_allowed`, with the topic check behind it) decides scope for the dispatcher, the librarian, the miner, the security audit, the chief hook and `team-status`. `engine_repo` is denied in it, so the librarian on 22 Dec found `prs=0` while 7 PRs merged in the engine repo, and the miner never read engine PR comments, reverts or blocked runs.

## Decision
Add `team_repo_learnable <owner/repo>` next to `team_repo_allowed`. It returns 0 when `team_repo_allowed` does, and also 0 for `engine_repo`. `team_repo_allowed` is unchanged, so every dispatch-side caller is unchanged.

## Which consumer gets which scope
| Consumer | Scope | Function |
|---|---|---|
| `team-dispatch` | dispatch | `team_repo_allowed` |
| chief hook (`team-chief-context.sh`) | dispatch | `team_repo_allowed`, `team_scope_repos` |
| `team-status` (scope section, board) | dispatch | `team_scope_repos` |
| `team-security` | dispatch | `team_repo_allowed` |
| `team-librarian` (PR lessons) | learn | `team_repo_learnable` |
| `team-miner` (candidate collection) | learn | `team_repo_learnable` |
| `team-miner` (filing targets) | dispatch plus the `engine` target | unchanged |

## Rules inside learn scope
- Engine repo: matched case-insensitively against `engine_repo`. It needs neither an `allow_repos` entry nor the topic.
- `deny_repos` and the private config repo: still excluded. A `deny_repos` entry naming the engine repo wins.
- Every other repo: exactly the dispatch rule, topic included, with the same fail-closed behaviour (a failed owner search returns 2).
- The engine repo is decided without the topic search, so a failed search for its owner does not hide it.

## Topic for the engine repo
Not required. The topic exists because only a repo admin can set it, so it proves the owner opted a repo in to be worked on. `engine_repo` is named explicitly in the private `config.json`, which is a stronger opt-in than a topic, and learn scope is read-only: it can never claim an issue, label or run an engineer. Requiring the topic would add a tag the owner must remember on the one repo they cannot forget.

## Miner
`list_repos` checks `team_repo_learnable`, so the engine repo lands in `active.txt` and gets its PR comments, issue comments and review-eval mining (reverts, fixes) like any repo. It is kept out of `targets.txt`: the miner already files engine classes under the fixed `engine` target, and a second `owner/engine` target would duplicate it. Blocked runs are read from the local run records, which already include engine runs.

## Not changed
Dispatch, the chief hook and `team-status` keep `team_repo_allowed`/`team_scope_repos`. A test proves the engine repo is never dispatched, listed on the chief board or counted in the status scope, with and without a topic.

## Limits
The engine repo is reached through `owners`: its owner must be in `owners` for the PR search and repo list to see it. That already holds for the engine owner today.
