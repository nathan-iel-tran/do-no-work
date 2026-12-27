## Why

The slowest hosted Ubuntu shard sets the wall time of the `test (ubuntu-latest)` check. Over 5 green runs of the three-part leg (chore-213) the part Tests steps had medians 158 / 184 / 162 s, and every shard also repeated 4 s of tree-wide static checks (shell syntax 1 s, parts coverage 1 s, changelog fragments 2 s).

- A fourth part splits the same suites across one more hosted job; the setup (14 s) runs in parallel, so it costs runner minutes, which are free for this public repo, not wall time.
- The static checks look at the tree, not at a part, so they run once in their own job.

## What Changes

- `.github/workflows/ci.yml`: the `shard` matrix rows for `ubuntu-latest` become parts 1 to 4 of 4. macOS stays 1 and 2 of 2.
- `.github/workflows/ci.yml`: a `static` job runs the shell syntax check, `--check-parts 4` for Ubuntu, `--check-parts 2` for macOS (with the macOS seconds file) and the changelog fragment check once; the shards no longer run the coverage and changelog checks. The shell syntax check also stays in macOS part 1, so scripts still parse under the macOS bash (3.2 on hosted runners). `test (<os>)` needs `static` and fails unless it and every shard passed.
- `tests/ci_workflow_test.sh`: asserts 4 Ubuntu parts, the `static` job and the aggregator reading both results.
- `docs/config.md`, `docs/operations.md`: describe the four parts and the static job.

## Impact

Required checks `test (ubuntu-latest)` and `test (macos-latest)` keep their names. New check names: `static`, `shard (ubuntu-latest 4/4)`; the other Ubuntu shards read `/4`. None of the shard names is required.
