## Why

Merging main into the stacked feat-56 PRs after #112 was squashed left `bin/team-lib.sh` with the `_team_git_*` helper block (eight functions and the `_TEAM_GIT_*` variables) defined twice. Both copies are byte-identical today, so behaviour is unchanged, but a later fix to one copy would be silently overridden by the other.

## What Changes

- Remove the second, identical copy of the block from `bin/team-lib.sh`.
- `tests/portability_test.sh` fails when any function is defined twice in one file under `bin/`, `claude/hooks/`, `scripts/` or `install.sh`.

## Impact

- No behaviour change: the removed copy was identical to the one kept.
- No spec delta (internal duplication only).
