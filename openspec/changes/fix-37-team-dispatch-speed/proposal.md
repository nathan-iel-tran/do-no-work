## Why
`tests/team_dispatch_test.sh` is the slowest suite: 682 checks (675 `ok` lines), about 134s on a 12-core Linux box; the PR was first measured at 604 checks and 122s on macOS CI. CI runs suites in parallel, so this one suite is the critical path of the macOS job. The time is not waiting: it is process spawns (every tick runs the dispatcher, a fake `gh` and `jq`, `git`), repeated per case, in one serial file.

## What Changes
- Split the suite by topic into six `tests/team_dispatch_*_test.sh` files of about 25-30s each (core, handoff, finalise, review, question, answer) so `run-all.sh` spreads them across cores. The fake `gh`, `claude`, helpers and `new_env` move unchanged into `tests/team_dispatch_fixture.sh`, sourced by each (same pattern as `tests/claude_review_fixture.sh`).
- Build the seed remote once per suite and copy it per case instead of running `git init`, `add`, `commit` and a bare clone for every one of the ~130 environments.
- Every check keeps its name and its assertion; the six files together run the same 682 checks, and the sorted `ok` lines of the old single suite and the six suites diff empty.

## Non-goals
- No change to `bin/team-dispatch`, `bin/team-lib.sh` or any config knob: the dispatcher has no time setting that the tests wait on (stale-run timeout is already forced by backdating the pid file, polling is event-based through `wait_for`).
- No assertion removed or weakened, no new test-only hook in production code.
- Not a guard hook or deny-rule change: an agent can do nothing afterwards that it could not before. Installed machines need nothing beyond `dnw-apply`.

## Impact
- Files: `tests/team_dispatch_test.sh` (now the core suite), `tests/team_dispatch_{handoff,finalise,review,question,answer}_test.sh`, `tests/team_dispatch_fixture.sh`, `changelog.d/fix-37.md`, `tests/run-all.sh` (`SLOWEST_FIRST` lists the split suites so they start first), `docs/scripts.md`.
- No spec delta: no behaviour of the `software-team` capability changes.
