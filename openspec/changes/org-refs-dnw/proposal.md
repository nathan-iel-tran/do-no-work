## Why

The repo is moving from the personal account to the `nathan-iel-tran` org. The reusable `claude-review.yml`, its caller example, `repo-bootstrap` and the install docs hard-code the old owner.

## What Changes

- Owner refs in workflows, `bin/repo-bootstrap` (default `BOOTSTRAP_REVIEW_SRC`), docs, the caller example and `tests/review_test.sh` point at `nathan-iel-tran`.
- LICENSE copyright line and historical changelog text are untouched.

## Non-goals

- Refs to repos not moving (`ori-bot`, `personal-kb`, `feedback-api`, `password-store`) stay.
- Merge only after the repo is transferred.

## Capabilities

No spec delta: default repo owner string only.

## Impact

- `.github/workflows/*.yml`, `bin/repo-bootstrap`, `docs/`, `examples/`, `README.md`, `tests/review_test.sh`; changelog fragment chore-7.
