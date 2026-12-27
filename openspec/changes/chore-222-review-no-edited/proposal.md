## Why
- Speed pass of 27 Dec: about 30% of `claude-review` runs, roughly 112 a week across the fleet, re-review a head that has not changed. The `edited` event on `pull_request` fires for every title, body or base change, and the review reads the same diff again.

## What Changes
- `.github/workflows/review.yml` in this repo drops `edited` from the `pull_request` types: `[opened, synchronize, reopened, ready_for_review]`.
- `tests/claude_review_workflow_test.sh` now asserts this repo's caller has no `edited` and keeps the other four types.

## Non-goals
- `examples/claude-review-caller.yml` keeps `edited`; fleet callers are not changed here.
- No change to `claude-review.yml` or the verdict script.

## Impact
- `.github/workflows/review.yml` (review gate, owner merge), `tests/claude_review_workflow_test.sh`, changelog fragment.
- A body-only or title-only edit on a PR in this repo no longer starts a CI review, so `REVIEWED` and the review check stay as the last push left them.
- Retargeting a PR to another base no longer removes `REVIEWED` here; the verdict script still refuses to label a PR whose base changed during a run.
