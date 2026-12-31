## 1. Tests first

- [x] 1.1 `tests/team_dispatch_usage_wait_test.sh`: fixture from the real result shape; wait with a reset time, zone and day boundary, unusable reset times, forged text, not before the reset, resume after a long sleep with the worktree kept, two ticks at once, the wait bound, dry run
- [x] 1.2 `tests/team_status_waiting_test.sh`: the `waiting` line and `--json` fields

## 2. Code

- [x] 2.1 `bin/team-dispatch`: detect the limit, record `waiting`, resume due records in `keep` mode, bound the waits
- [x] 2.2 `bin/team-status`: list `waiting` runs

## 3. Docs

- [x] 3.1 `docs/team.md`, `changelog.d/feat-204.md`
