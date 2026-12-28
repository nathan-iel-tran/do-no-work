## ADDED Requirements

### Requirement: Review that did not run is reported as such
When the review job result is not success, or its structured output is missing, empty, not valid JSON or malformed, the verdict script SHALL record each such error in the ledger as `did_not_run` and the PR comment SHALL state `Review did not run: <error>`. The outcome SHALL be `needs-human`: a review that did not run SHALL NOT apply or keep `REVIEWED` and SHALL NOT be reported as a finding.

#### Scenario: Crashed review job
- **WHEN** the review job result is `failure`
- **THEN** the comment says `Review did not run: review job result: failure`, the outcome is `needs-human` and `REVIEWED` is not applied

#### Scenario: Unreadable output
- **WHEN** the structured output is empty or absent
- **THEN** the comment names the error under "Review did not run" and the outcome is `needs-human`

#### Scenario: Real finding
- **WHEN** the review ran and reports an important finding in the diff
- **THEN** the comment lists the finding and does not say the review did not run
