## Why
The size gate counts test lines against the 500-line cap, so authors trim tests to fit. #131 made four "trim to the PR size limit" commits and landed at 498 of 500. A gate that rewards deleting tests defeats TDD, and oversize is only found in CI after the push.

## What Changes
- `bin/pr-size` counts test-only files (`test` globs, default `tests/*_test.sh`) separately, against their own `test_limit` (default 1000), and prints both totals. Code is still capped at `limit` (500).
- Test-only is a path match on the glob list, nothing else: helpers under `tests/` (`*_lib.sh`, `*_fixture.sh`, `run-all.sh`) count as code.
- The `large-pr` label overrides either cap. Config is still read at the base commit.
- `.pre-commit-config.yaml` gains a `pre-push` hook running `bin/pr-size pre-push`: it counts the pushed sha against the open PR's base (else `origin/HEAD`), blocks only an over-limit PR without `large-pr`, warns and passes the first push of a branch with no PR, and exits 2 (fails the push) on a real error.

## Impact
- Affected spec: `pr-tooling`.
- Affected code: `bin/pr-size`, `.github/pr-size.conf`, `.pre-commit-config.yaml`, `tests/pr_size_test.sh`, `docs/scripts.md`, `docs/config.md`, `CLAUDE.md`.
