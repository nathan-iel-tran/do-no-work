## ADDED Requirements

### Requirement: Superseded cancelled checks
`gate-self-merge` SHALL ignore a check whose conclusion is `CANCELLED` only when a later run (a higher run id parsed from the check's details URL) of the same workflow name has every listed check `SUCCESS` or `SKIPPED` and `gh api repos/<repo>/actions/runs/<id>` confirms for that later run `status` `completed`, `conclusion` `success`, the same `workflow_id` as the cancelled check's own run, and `head_sha` equal to the PR head. It SHALL call that API only when a `CANCELLED` check exists, and any API or parse failure SHALL leave the check counted. A `CANCELLED` check with no such run, with no workflow name, or with no parseable run id SHALL still count as failing. `FAILURE`, `TIMED_OUT`, `STARTUP_FAILURE`, `ERROR`, `ACTION_REQUIRED` and pending checks SHALL always count, and a parse error SHALL answer `ask`.

#### Scenario: Cancelled run replaced by a green run
- **WHEN** run 10 of workflow `claude-review` has a `CANCELLED` job `second-analyze` and run 11 of the same workflow has all jobs `SUCCESS`, including a differently named `second-analyze (b1, 16)`
- **THEN** the cancelled job is ignored and the gate can allow

#### Scenario: Cancelled run with no completed successor
- **WHEN** a `CANCELLED` check has no later run of its workflow, or the later run has a failed, cancelled or pending job
- **THEN** the answer is `ask` with `failing check(s)` or `pending check(s)`

#### Scenario: Newer run only partly reported or not confirmed
- **WHEN** the later run lists only green jobs but the run API says `in_progress`, a different `workflow_id`, a different `head_sha`, or the call fails
- **THEN** the cancelled check still counts and the answer is `ask`

#### Scenario: Other red conclusions
- **WHEN** a check is `FAILURE`, `TIMED_OUT` or `ACTION_REQUIRED`, even with a green later run of its workflow
- **THEN** the answer is `ask`
