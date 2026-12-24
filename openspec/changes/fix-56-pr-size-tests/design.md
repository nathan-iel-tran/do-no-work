## Test cap
Squashed history (last 80 commits) shows test-file churn in a typical feature commit of 600-1000 lines, with code at 400-1100. A test cap of 1000 is twice the code cap: it fits a feature written test-first without trimming, yet still stops a single PR from carrying thousands of test lines unreviewed. It is a config key (`test_limit`), so it can move without code changes.

## What counts as a test
Only paths matching a `test` glob. Default `tests/*_test.sh` is the repo's suite naming. Anything else under `tests/` (libraries, fixtures scripts, runners) can hide logic, so it counts as code. `tests/fixtures/*` stays an `exclude`.

## Pre-push
`pr-size pre-push` reads `PRE_COMMIT_TO_REF` and `PRE_COMMIT_REMOTE_BRANCH`, counts against `origin/HEAD` first (a diff against a stacked parent is a subset, so nothing over-limit slips through) and returns without gh when within limits; only when over it finds the open PR with `gh pr list --head` and recounts against that PR's base as CI does; with no PR it counts against `origin/HEAD` and only warns, since `large-pr` cannot exist before the PR. gh failures, two PRs, or a base with no remote ref exit 2, which fails the hook (fail closed). The hook sets `always_run`, `pass_filenames: false`, `stages: [pre-push]`.
