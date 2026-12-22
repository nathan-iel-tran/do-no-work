## Why
The macOS test job is back over its budget. Main run 50719573708 (feat-52) took 21m21s on `macos-latest` with `./tests/run-all.sh` at 1257s; the job was 13.8 min right after #116 and the limit was raised to 30 min as a stopgap (#113). Issue #114 asks for the job under 15 minutes without weakening a test.

The runner has 3 cores and `run-all.sh` runs 3 suites at a time, so the job is CPU-bound: the suite seconds in the table add up to 3702s, which is 3 x 1234s. On Linux the same 84 suites cost 1381 CPU-seconds (559 user, 815 sys), so the time is process spawns, not waiting. Where it goes (bash xtrace, fixed fakes, counted per suite):
- `tests/test_isolation_test.sh` re-runs 19 hook suites under a fresh `HOME` after `run-all.sh` has already run each of them: 274 of 1655 CPU-seconds (16%) is the same suites twice, and the isolation suite alone ran 300s on macOS.
- Every `team-dispatch` tick costs about 250 process spawns (124 bash subshells, 130 external commands); one suite such as `team_roles` runs 200 ticks. About a fifth of those are work a tick repeats or does not need: five `jq` calls to load a config whose `roles` is empty, a `mkdir -p` and a `tr | cut` pipeline per helper call, three `jq` calls to split one JSON object.
- The fake `gh` of the team suites spawns a subshell per repo key and per label list, and the poll helpers shell out to `find | wc | tr`; each suite also builds a fresh seed repository for every fixture environment.
- The macOS runner is idle about 20% of the time inside a suite (real time above user plus sys), so three suites on three cores leave it under-used; the Ubuntu runner already runs four.

## What Changes
- `tests/run-all.sh` does not run a suite twice: when the isolation shards are in the selection, the hook suites they run under a fresh `HOME` are reported as `covered` and run only there. `--only` with a glob that leaves a shard out still runs them directly. The list of covered suites and its split into shards live in `tests/isolation-suites.sh`, which the shards and `run-all.sh` both read, so they cannot drift.
- `tests/test_isolation_test.sh` becomes three shards (`test_isolation_test.sh`, `test_isolation_2_test.sh`, `test_isolation_3_test.sh`) over `tests/isolation_lib.sh`, so no single suite is longer than the rest. Every check name and assertion is kept; the suites with a wall-clock budget run one at a time in the last shard.
- `bin/team-lib.sh` and `bin/team-dispatch` drop spawns that return a value the process already has: the roles check is skipped for an empty `roles`, the state directory is created only when missing, the lock pid is read with `read`, `lc` and `clean` skip their pipelines for plain input, and `trusted_actor` reads its three fields in one `jq`. Behaviour and error messages are unchanged.
- The team fixtures copy one seed repository per suite instead of running `git init`, `add`, `commit` and `clone` for each environment, and the fake `gh` and the poll helpers use bash string operations instead of subshells and `find | wc | tr`.
- `.github/workflows/ci.yml` stops Spotlight indexing on the macOS runner (the test suites create thousands of files for `mds` to index) and sets `JOBS=4` for the macOS entry only (the Tests step's `env`); job names, matrix and timeouts are unchanged.

## Non-goals
- No assertion removed or loosened, no suite deleted, no timeout changed (`TEST_TIMEOUT`, `timeout-minutes`), no retry.
- No change to the `ci.yml` job layout or job names (required checks keep their names).
- No rewrite of `team-dispatch`; its spawn count is lowered only where a value is recomputed or a spawn is unneeded.

## Impact
- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before.
- `pr-tooling` "Test discovery and CI" gains one requirement and two scenarios for covered suites (spec delta).
- No installed machine needs anything beyond `dnw-apply`.
