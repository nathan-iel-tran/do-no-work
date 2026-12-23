## ADDED Requirements

### Requirement: Label events rerun a check only for its override label
`.github/workflows/pr-size.yml` and `.github/workflows/comment-check.yml` SHALL run their job on a `labeled` or `unlabeled` pull request event only when `github.event.label.name` is that workflow's override label (`large-pr`, `comments-ok`). For any other label the job SHALL be skipped, so it is never pending or failing. Events other than `labeled` and `unlabeled` SHALL run the job as before. `pr-size.yml` SHALL put a label event for a non-override label in a concurrency group different from every other event on the same PR, so a skipped run cannot cancel a real run.

#### Scenario: Adding REVIEWED
- **WHEN** `REVIEWED` is added to a PR
- **THEN** the `pr-size` and `comment-check` jobs are skipped and no real check starts

#### Scenario: Adding the override label
- **WHEN** `large-pr` is added or removed
- **THEN** the `pr-size` job runs and counts the PR again

#### Scenario: Label added during a push run
- **WHEN** `needs-human` is added while the `pr-size` job for a `synchronize` event is running
- **THEN** the running job is not cancelled
