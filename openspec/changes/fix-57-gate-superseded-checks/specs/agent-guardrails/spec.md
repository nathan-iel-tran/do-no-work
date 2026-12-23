## ADDED Requirements

### Requirement: Superseded cancelled checks
`gate-self-merge` SHALL ignore a check whose conclusion is `CANCELLED` only when the same workflow has a later run on the same head (a higher run id parsed from the check's details URL) in which every check completed with `SUCCESS` or `SKIPPED`. A `CANCELLED` check with no such run, with no workflow name, or with no parseable run id SHALL still count as failing. `FAILURE`, `TIMED_OUT`, `STARTUP_FAILURE`, `ERROR`, `ACTION_REQUIRED` and pending checks SHALL always count, and a parse error SHALL answer `ask`.

#### Scenario: Cancelled run replaced by a green run
- **WHEN** run 10 of workflow `claude-review` has a `CANCELLED` job `second-analyze` and run 11 of the same workflow has all jobs `SUCCESS`, including a differently named `second-analyze (b1, 16)`
- **THEN** the cancelled job is ignored and the gate can allow

#### Scenario: Cancelled run with no completed successor
- **WHEN** a `CANCELLED` check has no later run of its workflow, or the later run has a failed, cancelled or pending job
- **THEN** the answer is `ask` with `failing check(s)` or `pending check(s)`

#### Scenario: Other red conclusions
- **WHEN** a check is `FAILURE`, `TIMED_OUT` or `ACTION_REQUIRED`, even with a green later run of its workflow
- **THEN** the answer is `ask`
