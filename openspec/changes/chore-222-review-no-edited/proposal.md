## Why
- Speed pass of 27 Dec: about 30% of `claude-review` runs, roughly 112 a week across the fleet, re-review a head that has not changed. The `edited` event on `pull_request` fires for every title, body or base change, and the review reads the same diff again.
- A retarget is the one edit that changes what is reviewed: the diff against the new base differs, so the label from the old base must drop and the review must re-run.

## What Changes
- `.github/workflows/review.yml` in this repo keeps `edited` in the `pull_request` types and gates the job: `(github.event.action != 'edited' || github.event.changes.base) && <fork guard>`. A title or body edit skips the job; a retarget (`changes.base` is set) still runs it.
- `tests/claude_review_workflow_test.sh` asserts `edited` stays in this repo's types and that the job's `if:` carries the base-change gate and the fork guard.

## Non-goals
- `examples/claude-review-caller.yml` and fleet callers are unchanged.
- No change to `claude-review.yml` or the verdict script.

## Impact
- `.github/workflows/review.yml` (review gate, owner merge), `tests/claude_review_workflow_test.sh`, changelog fragment.
- A skipped caller job is a separate `claude-review` check and never replaces the `claude-review / review` result of an earlier run on the same head, the same as `pr-size`.
