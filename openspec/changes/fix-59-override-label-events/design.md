## Where the filter goes

`on.pull_request` filters by activity type, not by label name, so the workflow trigger cannot say "only for `large-pr`". The filter is a job-level `if:` on `github.event.label.name`. Actions string comparison is case-insensitive, matching GitHub's case-insensitive label names.

The condition is `!contains(fromJSON('["labeled","unlabeled"]'), github.event.action) || github.event.label.name == '<override>'`. Every other action (`opened`, `synchronize`, `reopened`, `edited`) keeps running.

## What a skipped job does to the check result

A job skipped by `if:` reports a check run with conclusion `skipped` (GitHub docs, "Using conditions to control job execution": a skipped job's check is reported as skipped, and for required checks a skipped job counts as success). The new check run is a new entry on the head SHA, and `gate-self-merge` keeps the latest run per name by `startedAt` and treats `SKIPPED` as passing. So a skip is never pending and never red, which fixes the PR #141 prompt. Whether it keeps the earlier real result depends on the check's name:

- Comment check: the real check is `comment-check / check` (the job inside the called workflow). When the caller job `comment-check` is skipped, the skipped run is named `comment-check`, a different name. The earlier `comment-check / check` result stays the latest for its name. (PR #141 shows the same pattern: `claude-review / second-check` is `SKIPPED` next to the real `claude-review / review`.)
- pr-size: the first version of this change kept the work in the `pr-size` job itself, so the skipped run had the same name and became the latest. An over-limit (failing) PR that then got `REVIEWED` would read as `skipped`, which the gate treats as passing. That is a real hole, so `pr-size` now works like Comment check: `pr-size.yml` is a caller job named `pr-size` that calls `pr-size-check.yml` (job `check`), and the real result is `pr-size / check`. A skipped caller run is named `pr-size` and never replaces it. The check was renamed from `pr-size` to `pr-size / check`; it is not in the repo ruleset's required checks and no script, hook or test matches the old name (grep of `bin/`, `claude/`, `scripts/`, `tests/`, docs). The doc and `CLAUDE.md` references are updated, and `pr-size-check.yml` joins `human_floor` next to `pr-size.yml`. `tests/label_noise_workflow_test.sh` feeds the real `gate-self-merge.sh` a failing real check followed by a skipped caller run and expects the gate to still ask.

The alternative of always running and having non-override events re-emit the previous conclusion keeps the result but not the speed: the run is still pending for several seconds, which is the bug.

## Concurrency

`pr-size.yml` has `cancel-in-progress: true` in one group per PR. A skipped label-noise run is still a workflow run, so without a change it would cancel a real `synchronize` run in flight and leave the real check cancelled (red). The group name gets a `-label` suffix for a label event whose label is not `large-pr`, so noise runs never share a group with real ones. `comment-check.yml` has no concurrency, so needs nothing.

## review.yml

`review.yml` triggers on `opened, synchronize, reopened, ready_for_review, edited`. No label events, so `REVIEWED` does not rerun `claude-review`, and the labels the review applies are untouched.
