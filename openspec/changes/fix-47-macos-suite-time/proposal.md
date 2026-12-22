## Why
The macOS test job is back over its budget. Main run 50719573708 (feat-52) took 21m21s on `macos-latest` with `./tests/run-all.sh` at 1257s; the job was 13.8 min right after #116 and the limit was raised to 30 min as a stopgap (#113). Issue #114 asks for the job under 15 minutes without weakening a test.

The runner has 3 cores and `run-all.sh` runs 3 suites at a time, so the job is CPU-bound: the suite seconds in the table add up to 3702s, which is 3 x 1234s. On Linux the same 84 suites cost 1381 CPU-seconds (559 user, 815 sys), so the time is process spawns, not waiting. Where it goes (bash xtrace, fixed fakes, counted per suite):
- `tests/test_isolation_test.sh` re-runs 19 hook suites under a fresh `HOME` after `run-all.sh` has already run each of them: 274 of 1655 CPU-seconds (16%) is the same suites twice, and the isolation suite alone ran 300s on macOS with `TEST_TIMEOUT=300`.
- Every `team-dispatch` tick costs about 250 process spawns (124 bash subshells, 130 external commands); one suite such as `team_roles` runs 200 ticks. Part of that is recomputed per call: `team_repo_allowed` re-runs two `git` calls, `sed` and `tr` to derive the config repo on every call (about 8 spawns, 570 calls in `team_security`, 520 in `team_miner`), and `team_cfg` forks `jq` for a value that never changes inside a tick (9 per tick).
- `review_eval_adversarial` builds each of 21 fixture worlds with about 25 `git` and `jq` spawns and calls `adv_hostname` (`tr`, `jq`) per case.

## What Changes
- `tests/run-all.sh` does not run a suite twice: when `test_isolation_test.sh` is in the selection, the suites it runs under a fresh `HOME` are reported as `covered` and run only there. `--only` with a glob that excludes the isolation suite still runs them directly. The list of covered suites moves to `tests/isolation-suites.sh`, which `test_isolation_test.sh` and `run-all.sh` both read, so they cannot drift.
- `tests/test_isolation_test.sh` keeps every check name and assertion; it only changes where the suite list comes from.
- Per-call recomputation in `bin/team-lib.sh` is done once per process: the config repo behind `team_repo_allowed`. Behaviour and error messages are unchanged.
- Fixture and fake costs in the heaviest suites are cut (repeated `git` and `jq` spawns per case) with every check name and assertion kept; per-suite before and after numbers are in the PR.

## Non-goals
- No assertion removed or loosened, no suite deleted, no timeout changed (`TEST_TIMEOUT`, `timeout-minutes`), no retry.
- No change to the `ci.yml` job layout or job names (required checks keep their names).
- No rewrite of `team-dispatch`; its spawn count is lowered only where a value is recomputed per call.

## Impact
- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before.
- `pr-tooling` "Test discovery and CI" gains one sentence and scenario for covered suites (spec delta).
- No installed machine needs anything beyond `dnw-apply`.
