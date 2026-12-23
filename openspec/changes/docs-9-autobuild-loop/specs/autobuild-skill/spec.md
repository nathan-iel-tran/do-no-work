## ADDED Requirements

### Requirement: Review before push and single report
The skill SHALL direct each builder agent to plan then implement test-first, run the targeted suites, `pr-size local` and an independent reviewer on the local diff in parallel before pushing, push only after that review passes, wait for CI in the background until every required check is green, and report once at the end.

#### Scenario: Builder finishes a round
- **WHEN** a builder has a local commit
- **THEN** it pushes only after the local-diff review passes and reports only after CI is green

### Requirement: Main session gate order
The skill SHALL have the main session run the final-head independent review, then `bin/review-pass`, then label, merge and `dnw-apply`, and never run two PRs on the same files at once.

#### Scenario: Two PRs touch one file
- **WHEN** two features touch the same file
- **THEN** they are not in flight at the same time

### Requirement: ci-wait documents the foreground cap
`bin/ci-wait` SHALL state in its header that a foreground Bash call is capped at 10 minutes and name the `run_in_background` and `CI_WAIT_TIMEOUT=570` patterns.

#### Scenario: Reading the header
- **WHEN** a caller reads the ci-wait header
- **THEN** it names the 10-minute cap and both patterns
