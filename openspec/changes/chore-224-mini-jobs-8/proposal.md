## Why

The Mini shard jobs at JOBS=5 took 235-304 s in 10 full-suite runs (for example run 52065119153: 289 s and 265 s, Tests steps 261 s and 239 s). Most suites wait on subprocesses and files, so the 10-core Mini (4 performance, 6 efficiency) has room for more than one suite per core slot used today.

- Raising JOBS from 5 to 8 runs more suites at once in each of the two macOS parts (16 suites over 10 cores at most).
- The longest suite, `team_chief_answer_test.sh`, took 270-273 s of the 300 s `TEST_TIMEOUT` at JOBS=8 unsplit; chore-222 splits it, so this change merges after #225 and #218.

## What Changes

- `.github/workflows/ci.yml`: the `JOBS` value of the Tests step for self-hosted runners goes from 5 to 8.
- `tests/ci_workflow_test.sh`: the JOBS assertions read 8, and the core guard bounds JOBS x parts at 16 (1.6 times the Mini's 10 cores) with the reason in its name.
- `changelog.d/chore-224.md`.

## Impact

Merge order: this change merges after #225 (chore-222, splits `team_chief_answer_test.sh`) and #218. Merged on the unsplit suite it can time out a Mini shard; the PR states the same under Risk. `TEST_TIMEOUT` is not raised to cover it.

No check names change. `TEST_TIMEOUT` is untouched. The longest suite must stay under about 240 s (80% of the timeout) at JOBS=8; if it does not, the change falls back to 7.
