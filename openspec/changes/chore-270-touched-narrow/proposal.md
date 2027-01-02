## Why

A pull request that changes a file only a few suites use still gets the full macOS set. In a replay of 162 pull request and merge group runs since the Mini booted (29 Dec 2026), 67 of them were planned full and a full macOS set is about 1,727 core-seconds on the Mini. The files that forced it include `tests/suite-seconds*.txt`, test helpers and fixtures under `tests/`, workflows other than `ci.yml`, and `scripts/review-eval/lib`. Each of them is used by a few suites, and the suites that use it can be found by searching who names it.

- Files that stay `full`: the runner (`tests/run-all.sh`), the isolation shards (`tests/isolation*.sh`), the stub shim the runner builds (`tests/stub_lib.sh`, `tests/stub_shim.c`), `scripts/ci-*.sh`, `ci.yml` and the rest of `.github/`, the installers and every shared library outside `tests/` and `scripts/review-eval/`. Any doubt stays `full`.
- The replay in the PR body gives the full plans before and after and checks that the three Mac-only failures of that period are still selected.

## What Changes

- `scripts/ci-plan.sh`: `tests/suite-seconds*.txt`, other `tests/` helpers and fixtures, and `.github/workflows/*.yml` other than `ci.yml` are no longer CI files, so `ci-touched-suites.sh` decides. `tests/run-all.sh`, `tests/isolation*.sh`, `scripts/ci-*.sh`, `ci.yml` and other `.github/` files still give the full plan. A top-level `tests/*_test.sh` is a suite whatever its name.
- `scripts/ci-touched-suites.sh`: a `tests/` helper or fixture selects the suites that name its file name or glob its directory, through helpers that name helpers (the same search as for a script a helper names), and runs everything when none does. A file under `scripts/review-eval/` selects the suites of every file of that directory that names it or loads it through a glob of its directory (`<dir>/*`, quoted or not), followed through the directory; a file outside the directory that sources it, or that nothing names, runs everything.
- `tests/ci_plan_test.sh`, `tests/ci_touched_suites_test.sh`, docs.

## Impact

Required checks and the shard names keep their names. A pull request that changes only such a file runs one macOS part with the suites found, instead of two parts running everything. The push to `main` still runs the full set, and Ubuntu runs it on every event. The merge group tree skip (`ci-tree-dedupe.sh record`) only records a tree when the touched suites say `full`, so fewer pull requests record a tree and fewer merge groups skip.
