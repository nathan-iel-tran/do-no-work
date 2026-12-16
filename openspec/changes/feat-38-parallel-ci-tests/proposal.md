## Why

The `ci` workflow takes about 12 minutes. The `Tests` step is 713s on macos-latest and 398s on ubuntu-latest because `tests/run-all.sh` runs about 57 suites strictly one after another, while the suites are independent and each builds its own throwaway `HOME`.

## What Changes

- `tests/run-all.sh` runs suites concurrently, at most `JOBS` at a time (default: core count, then 4). `JOBS=1` keeps the serial, live-streamed behaviour. Each parallel suite logs to its own file; the summary keeps list order and the log of every failed suite is printed after it.
- `SUITE_DIR` (default `tests`) points the runner at another directory of `*_test.sh` files, so the runner can be tested with fake suites.
- `tests/run_all_test.sh` covers the runner. Suites that share state under parallel runs are fixed to use `mktemp`.

## Non-goals

- Changing which suites exist or what they assert.
- Changing the CI matrix, branch protection or rulesets; macOS stays on every PR so bash 3.2 and BSD breakage is caught before merge.
- Parallelising inside a single suite.

## Impact

- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before.
- No installed machine needs anything beyond `dnw-apply`; nothing installed changes.
