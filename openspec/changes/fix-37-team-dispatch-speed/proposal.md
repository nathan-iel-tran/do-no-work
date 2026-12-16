## Why
`tests/team_dispatch_test.sh` is the slowest suite: 604 checks, about 100s on a 12-core Linux box, 73s on ubuntu CI and 122s on macOS CI. CI runs suites in parallel, so this one suite is the critical path of the macOS job. The time is not waiting: it is process spawns (every tick runs the dispatcher, a fake `gh` and `jq`, `git`), repeated per case, in one serial file.

## What Changes
- Split the suite by section into five `tests/team_dispatch_*_test.sh` files so `run-all.sh` spreads them across cores. The fake `gh`, `claude`, helpers and `new_env` move unchanged into `tests/team_dispatch_fixture.sh`, sourced by each (same pattern as `tests/claude_review_fixture.sh`).
- Build the seed remote once per suite and copy it per case instead of running `git init`, `add`, `commit` and a bare clone for every one of the ~130 environments.
- Every check keeps its name and its assertion; the five files together run the same 604 checks.

## Non-goals
- No change to `bin/team-dispatch`, `bin/team-lib.sh` or any config knob: the dispatcher has no time setting that the tests wait on (stale-run timeout is already forced by backdating the pid file, polling is event-based through `wait_for`).
- No assertion removed or weakened, no new test-only hook in production code.
- Not a guard hook or deny-rule change: an agent can do nothing afterwards that it could not before. Installed machines need nothing beyond `dnw-apply`.

## Impact
- Files: `tests/team_dispatch_test.sh` (now the core suite), `tests/team_dispatch_{handoff,finalise,review,answer}_test.sh`, `tests/team_dispatch_fixture.sh`, `changelog.d/fix-37.md`.
- No spec delta: no behaviour of the `software-team` capability changes.
