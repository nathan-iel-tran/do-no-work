## ADDED Requirements

### Requirement: Learn scope
`team_repo_learnable` SHALL return success for every repo `team_repo_allowed` allows and for `engine_repo` (case-insensitive), without requiring `allow_repos` or `allow_topic` for the engine repo, and SHALL fail for any `deny_repos` match and for the GitHub repo of `$TEAM_CONFIG_DIR`'s own `origin` remote. `team-librarian` and `team-miner` SHALL collect from the learn scope. Dispatch, the chief hook and `team-status` SHALL keep `team_repo_allowed` and SHALL never include `engine_repo`. The miner SHALL NOT add `engine_repo` to its filing targets.

#### Scenario: Engine repo learned from, not dispatched
- **WHEN** `engine_repo` is `o/engine`, `allow_repos` is `["o/*"]` and `allow_topic` is set but `o/engine` lacks the topic
- **THEN** `team_repo_learnable o/engine` succeeds, `team_repo_allowed o/engine` fails and `team-dispatch --dry-run` lists no `o/engine` issue

#### Scenario: Denied engine repo
- **WHEN** `deny_repos` contains `o/engine`
- **THEN** `team_repo_learnable o/engine` fails

## MODIFIED Requirements

### Requirement: Nightly librarian
`bin/team-librarian` SHALL, for the given date (default yesterday in the host's local timezone), collect the `## Lessons` sections of PRs merged that day in learn-scope repos (allowed repos plus `engine_repo`), pass them as fenced data to `claude -p --agent librarian` running in `$TEAM_CONFIG_DIR`, and accept only changes under `lessons/`. Lesson files SHALL carry `last_verified`. Every night, with or without lessons, the script SHALL flag each lesson whose `last_verified` is more than `stale_after_days` before today with `stale: true` and a `stale_reason`, in the same commit and counted in the summary; lessons are never deleted. It SHALL make at most one commit per night, with the message `librarian: +<added> lessons, <merged> merged, <stale> flagged stale`, then `git pull --rebase` and a plain `git push` with no force flag. On a rebase conflict it SHALL abort the rebase, keep the commit local, notify the owner and exit 1. It SHALL run `reindex_command` only when set and SHALL append one line to today's `daily_log` section when set. No other team command SHALL run `reindex_command`.

#### Scenario: Night with lessons
- **WHEN** two merged PRs in allowed repos carry `## Lessons` and the agent reports 1 added, 1 merged, 0 stale
- **THEN** one commit `librarian: +1 lessons, 1 merged, 0 flagged stale` is pushed without `--force` and the daily log gains one librarian line

#### Scenario: Night without lessons
- **WHEN** no PR merged that day has a `## Lessons` section and no lesson is stale
- **THEN** no commit is made and the daily log says so

#### Scenario: Default day is yesterday
- **WHEN** the librarian runs without `--date` on 2026-12-16
- **THEN** it searches PRs merged on 2026-12-15, and an explicit `--date` overrides that

#### Scenario: Engine repo lessons
- **WHEN** a PR merged that day in `engine_repo` carries `## Lessons`
- **THEN** its lessons reach the agent
