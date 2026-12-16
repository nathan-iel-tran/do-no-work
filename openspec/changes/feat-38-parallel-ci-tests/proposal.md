## Why

The `ci` workflow takes about 12 minutes. The `Tests` step is 713s on macos-latest and 398s on ubuntu-latest because `tests/run-all.sh` runs about 57 suites strictly one after another, while the suites are independent and each builds its own throwaway `HOME`. Every PR also pays for the slow macOS job.

## What Changes

- `tests/run-all.sh` runs suites concurrently, at most `JOBS` at a time (default: core count, then 4). `JOBS=1` keeps the serial, live-streamed behaviour. Each parallel suite logs to its own file; the summary keeps list order and the log of every failed suite is printed after it.
- `SUITE_DIR` (default `tests`) points the runner at another directory of `*_test.sh` files, so the runner can be tested with fake suites.
- `ci.yml` runs the `test` job on `ubuntu-latest` for pull requests, and on `ubuntu-latest` and `macos-latest` for pushes to `main`.
- `tests/run_all_test.sh` covers the runner. Suites that share state under parallel runs are fixed to use `mktemp`.

## Non-goals

- Changing which suites exist or what they assert.
- Changing branch protection or rulesets.
- Parallelising inside a single suite.

## Impact

- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before.
- No installed machine needs anything beyond `dnw-apply`; nothing installed changes.
- macOS-only breakage is caught after merge to `main` instead of on the PR. The `protect-main` ruleset requires `test (macos-latest)`; with the PR matrix reduced that check is never reported on a PR, so the owner must drop it from the ruleset (or make it push-only) for PRs to merge.
