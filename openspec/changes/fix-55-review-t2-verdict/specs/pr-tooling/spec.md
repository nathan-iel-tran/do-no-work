## ADDED Requirements

### Requirement: Review verdict exit status
`scripts/claude-review-verdict.sh` SHALL, as an exception to any rule that only an applied `REVIEWED` exits 0, exit 0 when it applied `REVIEWED`, and also when it applied `needs-human` solely because of policy holds: every reason code is `t2`, `review_config` or `human_floor`. It SHALL never apply `REVIEWED` for those. It SHALL exit 1 when any other reason is present (an important finding, an error, a coverage gap, the size cap, an unreadable result) and on a failed second-check hand-off.

#### Scenario: T2 with no findings
- **WHEN** the PR changes a T2 path and the result has no findings
- **THEN** `needs-human` is added, `REVIEWED` is not and the exit code is 0

#### Scenario: T2 with an important finding
- **WHEN** the PR changes a T2 path and an in-diff finding is `important`
- **THEN** `needs-human` is added and the exit code is 1

### Requirement: Second-check batch artifact layout
Each second-check batch artifact SHALL hold its files under a directory named `claude-review-second-batch-<head sha>-<batch id>`, and the second-check job SHALL download all batch artifacts with `merge-multiple: true`, so the layout is the same for one artifact and for many.

#### Scenario: One batch
- **WHEN** the plan has one batch
- **THEN** the batch's files are read from `<dir>/claude-review-second-batch-<sha>-<id>/`

#### Scenario: Several batches
- **WHEN** the plan has several batches
- **THEN** each batch's files are read from its own directory under the same root
