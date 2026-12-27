## Why

The two self-hosted Mac Mini runners are the bottleneck of `test (macos-latest)`. Over 33 green pull request runs (27 Dec 2026, Actions jobs API) push to required checks green took p50 900 s and p90 1877 s; the macOS shard queue wait was p50 315 s / p90 959 s (part 1) and 166 s / 1032 s (part 2), while the macOS run itself was p50 269 s / 187 s and a Linux part about 135 s with about 8 s of queue.

- Of 25 sampled pull request macOS logs, 16 were already scoped by `scripts/ci-touched-suites.sh` to a few suites (mean 138 s per part) and 10 ran everything (mean 306 s per part), yet every run took both macOS parts, so both runners.
- A scoped list fits one part, and a pull request that changes only prose needs no macOS run at all. Deciding that before the shard matrix exists frees a Mini runner per pull request.

## What Changes

- `scripts/ci-plan.sh` (new): reads the changed paths of a pull request on stdin and prints `matrix=<json>` and `suites=<list>` for `$GITHUB_OUTPUT`. The four Ubuntu parts are always in the matrix. Pull request: no macOS entry when every path is prose; two macOS parts running everything when a CI file changed (`.github/**`, `scripts/ci-*.sh`, `tests/run-all.sh`, `tests/suite-seconds*.txt`, any other `tests/` file that is not a top-level `tests/<name>_test.sh`) or `scripts/ci-touched-suites.sh` prints `full`; otherwise one macOS part (`1/1`) running the printed suites. `merge_group` and `push`: two macOS parts, everything. A failing `ci-touched-suites.sh` fails the script.
- `.github/workflows/ci.yml`: a hosted `plan` job runs it; the `shard` job needs `plan`, takes its matrix from `fromJSON`, gets `SUITES` from the plan output, and the `Pick the suites this pull request touches` step goes. A failed plan skips `shard`, so both required checks fail.
- `tests/ci_plan_test.sh` (new) covers the decisions and the workflow step; `tests/ci_workflow_test.sh` reads the matrix rows from a push plan and drops the assertions of the removed step.

## Impact

Required checks `test (ubuntu-latest)` and `test (macos-latest)` keep their names and still report on every pull request and merge group: `shard` is one matrix job whose result is `success` when macOS has no entries. Shard names keep `shard (<os> <part>/<parts>)`; a scoped pull request now has `shard (macos-latest 1/1)`. Whether push to checks green improves can only be measured once 10 or more pull request runs have landed on main with this change.
