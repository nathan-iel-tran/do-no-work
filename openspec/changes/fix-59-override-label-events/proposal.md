## Why
fix-59. `pr-size.yml` and `comment-check.yml` run on every `labeled` and `unlabeled` event so their override labels (`large-pr`, `comments-ok`) take effect. Any other label change reruns them too. On PR #141, adding `REVIEWED` started new `pr-size` and `Comment check` runs (51297293971, 51297294963). The merge one second later hit "2 pending checks" in `gate-self-merge` and prompted the owner.

## What Changes
- `pr-size.yml`: job `pr-size` is now a caller of the new `pr-size-check.yml` (job `check`), so the real check is `pr-size / check`. The caller runs on a `labeled` or `unlabeled` event only when `github.event.label.name` is `large-pr`. Every other event type is unchanged. A skipped caller run (named `pr-size`) cannot replace an earlier failing `pr-size / check`, as with Comment check.
- `.github/review-policy.json`: `pr-size-check.yml` joins `human_floor`.
- `pr-size.yml`: a label event for any other label gets its own concurrency group, so its skipped run cannot cancel a real run in flight for the same PR.
- `comment-check.yml`: job `comment-check` runs on a `labeled` or `unlabeled` event only when the label is `comments-ok`.
- A new test file `tests/label_noise_workflow_test.sh` evaluates both conditions and the concurrency group against label events.
- `docs/config.md` says which label events rerun the check.

## Non-goals
- `review.yml` / `claude-review.yml`: `review.yml` has no `labeled` trigger, so adding `REVIEWED` does not rerun it. No change.
- No change to what labels the review applies, to `gate-self-merge`, or to `bin/pr-size`.
- `pr-size` stays hardcoded to `large-pr` in the workflow; a different `label` in `.github/pr-size.conf` needs the workflow edited with it (both are `human_floor`).

## Impact
Specs: `pr-tooling` (new requirement). Code: two workflow files, one test file, docs.
