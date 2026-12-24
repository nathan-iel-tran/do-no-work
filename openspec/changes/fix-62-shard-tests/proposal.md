## Why

fix-62, from the 24 Dec 2026 CI speed audit of the week 17 to 24 Dec:

- What is left per push once the macOS leg moved to the Mini is the test job: 6.3 min median on hosted Ubuntu (1,347 suite-seconds on 4 cores, longest suite 120 s) and 5.9 min on the Mini (7.2 min when both Mini runners are busy). A pull request is pushed 5.4 times on average and then runs again in its merge group, so a merged PR pays for about 5.8 test runs per leg.
- Caching is not a lever (setup is under 20 s); the Tests step is 95% of the job.
- A CI wall is the longer of the two legs, so splitting Ubuntu alone moves nothing: both legs have to be split. Ubuntu in two parts should finish in about 3.2 min. The Mini was only ever measured with two full suites at once (3,330 suite-seconds in 8.0 min, which puts one PR's 1,665 at about 4.0 min across both runners), so the macOS half needs a timing run before it is trusted.

## What Changes

- `tests/run-all.sh --part <i>/<n>` runs one of n parts. Suites are dealt out longest first, each to the part with the least recorded time so far (ties by name), from `tests/suite-seconds.txt` (suite name, recorded seconds; a suite with no entry counts as 5 s, so a new `tests/*_test.sh` still lands in a part without any edit). `--list --part i/n` prints a part. `--check-parts <n>` exits non-zero unless the n parts together are exactly the `--list` set, each suite in exactly one part, no part empty. `--part` combines with `--only`.
- `.github/workflows/ci.yml`: the `test` matrix job becomes `shard`, one job per OS and part (`shard (ubuntu-latest 1/2)`, ...), each running `--check-parts` and then `--part`. A new `test (<os>)` job runs on a hosted Ubuntu runner, needs every shard and fails unless they all succeeded, so the required checks stay `test (ubuntu-latest)` and `test (macos-latest)`. On the Mini each shard runs `JOBS=5`, so the two shards together use the 10 cores once.
- `tests/suite-seconds.txt` holds the mean seconds per suite over six green CI runs of 24 Dec (three merge groups and three pushes, both legs), so the two parts balance on both OSes.
- `tests/run_all_parts_test.sh` (new): the union of the parts equals the suite list for 1 to 5 parts, a suite is in exactly one part, the split is the same on every call, the two halves of the recorded timings are within 20% of each other, an unlisted suite still lands in a part, a bad `--part` exits 2, and a name the split cannot carry makes `--check-parts` fail. `tests/ci_workflow_test.sh` follows the matrix: the rows of each OS are parts 1 to n of n, the aggregator needs the shard job, the required names are unchanged, the Mini's `JOBS` is 5.
- Docs: `docs/operations.md` (Testing, What CI runs), `docs/config.md` (CI card).

## Measurement (Mini, two runners)

Recorded in the PR's Proof from real CI runs on `mini-1` and `mini-2`: the unsharded test job alone, the two shards alone, and both again with a second run in flight (the owner is raising merge-queue build concurrency to 2, so two merge groups can share the two Mini runners). If the Mini half does not save time, the macOS leg ships as one part and the PR says why; the Ubuntu leg is split either way.

## Safety

No suite is dropped: `--check-parts` compares the parts to the suite list on every shard job before any test runs, `ci_workflow_test.sh` fails when a matrix row is missing, and the `test (<os>)` job fails unless every shard job passed. Every suite still runs on every push, once per leg. The isolation suites (`tests/test_isolation*_test.sh`) and the suites they cover keep their meaning: covered suites are marked covered in whichever part holds them, and the isolation suites themselves run in whichever part holds them, so each hook suite still runs once per leg.

The `test (<os>)` job needs all shards of both OSes, because a job can only need a whole matrix job: a red macOS shard turns `test (ubuntu-latest)` red as well once every shard has finished. The failing shard job is named in the check list. The required checks gate the same as before (both must pass).

This change touches no guard hook and no deny rule. Already-installed machines need nothing beyond pulling `main`. The Mini's job hook allows jobs of this repository's `ci.yml`, which the shard jobs are.

## Non-goals

- No change to which suites run, to `JOBS` on Ubuntu and hosted macOS, to runner routing, to the ruleset or required check names, or to the Windows, `public-safety` and `gitleaks` jobs.
- No change to the three `test_isolation` shards (a different split, inside one suite run).
- No skip of the push run's tests: that is fix-61.

## Overlap

PR #145 (feat-62) touches no workflow file and none of `tests/run-all.sh`, `ci_workflow_test.sh` or the files below. Both PRs edit `docs/config.md` (#145 one row near the end, this change the CI card) and neither touches `docs/REFERENCE.md` here. PR #147 (fix-61) also edits `ci.yml`; whichever merges second rebases onto the first: the `dedupe` job and the `needs` and `if` lines move from the `test` job to the `shard` job and the new `test (<os>)` job.
