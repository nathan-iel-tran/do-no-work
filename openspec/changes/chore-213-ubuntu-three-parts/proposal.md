## Why

The hosted Ubuntu leg ends last in 8 of 13 PR `ci` runs (the macOS PR leg runs only touched suites). Over those 13 runs since 26 Dec 01:03Z (after #148):

- Created to last `test (<os>)` end: median 351 s.
- Ubuntu shard wall: part 1/2 236 s [184-300], part 2/2 254 s [202-346]; `Tests without a terminal` 221 / 240 s.
- Split simulation from the Ubuntu per-suite seconds and `run-all.sh --list --part i/n`: 2 parts 1033 / 1183 suite-s, 3 parts 732 / 783 / 701 suite-s; simulated PR run median 351 -> about 266 s.

Hosted Ubuntu runners are free for this public repo; the cost is one more hosted job per run.

## What Changes

- `.github/workflows/ci.yml`: the `shard` matrix rows for `ubuntu-latest` become parts 1, 2 and 3 of 3. The macOS rows stay 1 and 2 of 2 and the Mini keeps `JOBS=5` per part (two runners, 10 cores).
- `tests/ci_workflow_test.sh`: asserts each OS's own part count.
- `docs/config.md`, `docs/operations.md`: describe the per-OS part count.

## Impact

Ubuntu check names gain `shard (ubuntu-latest 3/3)` and the others read `/3`; the required checks `test (ubuntu-latest)` and `test (macos-latest)` are unchanged.
