## Test cap
Squashed history (last 80 commits) shows test-file churn in a typical feature commit of 600-1000 lines, with code at 400-1100. A test cap of 1000 is twice the code cap: it fits a feature written test-first without trimming, yet still stops a single PR from carrying thousands of test lines unreviewed. It is a config key (`test_limit`), so it can move without code changes.

## What counts as a test
Only paths matching a `test` glob. Default `tests/*_test.sh` is the repo's suite naming. Anything else under `tests/` (libraries, fixtures scripts, runners) can hide logic, so it counts as code. `tests/fixtures/*` stays an `exclude`.

## Pre-push
`pr-size local` defaults BASE to `origin/HEAD`; with none it exits 2, which fails the hook (fail closed). The hook sets `always_run`, `pass_filenames: false`, `stages: [pre-push]`.
