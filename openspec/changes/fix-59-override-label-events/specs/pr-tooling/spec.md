## ADDED Requirements

### Requirement: Label events rerun a check only for its override label
`.github/workflows/pr-size.yml` and `.github/workflows/comment-check.yml` SHALL be thin caller workflows: one job that calls a reusable workflow (`.github/workflows/pr-size-check.yml`, and the fleet comment-check workflow), so the real result is reported as `pr-size / check` and `comment-check / check` and the caller job's own name is never a real result. The caller job SHALL run on a `labeled` or `unlabeled` pull request event only when `github.event.label.name` is that workflow's override label (`large-pr`, `comments-ok`). For any other label the caller job SHALL be skipped, so no real check starts and none is pending. A skipped caller run SHALL NOT replace an earlier `pr-size / check` or `comment-check / check` result, because it carries a different check name. Events other than `labeled` and `unlabeled` SHALL run the check as before. `pr-size.yml` SHALL put a label event for a non-override label in a concurrency group different from every other event on the same PR, so a skipped run cannot cancel a real run. `.github/workflows/pr-size-check.yml` SHALL be on the review policy's `human_floor` with `pr-size.yml`.

#### Scenario: Adding REVIEWED
- **WHEN** `REVIEWED` is added to a PR
- **THEN** the `pr-size` and `comment-check` caller jobs are skipped and no real check starts

#### Scenario: Adding the override label
- **WHEN** `large-pr` is added or removed
- **THEN** `pr-size / check` runs and counts the PR again

#### Scenario: Label added during a push run
- **WHEN** `needs-human` is added while `pr-size / check` for a `synchronize` event is running
- **THEN** the running check is not cancelled

#### Scenario: Label added to an over-limit PR
- **WHEN** a PR has a failing `pr-size / check` and a non-override label is then added
- **THEN** the merge gate still sees the failing `pr-size / check` as the latest result for that name
