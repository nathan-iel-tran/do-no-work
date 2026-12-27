## ADDED Requirements

### Requirement: Superseded failed checks in land check
`land.sh check` SHALL NOT count a completed check that is not green when another check on the head has the same name and the same workflow name, a higher run id and the conclusion `SUCCESS`, the run id being parsed from `/actions/runs/<id>` in the details URL of both checks. A newer `SKIPPED` or `NEUTRAL` check, a check with no parseable run id on either side, a check of another workflow name, or an older passing run SHALL NOT clear it.

#### Scenario: Failure replaced by a newer success
- **WHEN** `claude-review / review` is `FAILURE` in run 300, `CANCELLED` in run 400 and `SUCCESS` in run 500 of the same workflow
- **THEN** none of the three is named as red

#### Scenario: Success followed by a failure
- **WHEN** the `SUCCESS` row is from an older run than the `FAILURE` row
- **THEN** the last line is `REFUSED:` and names the check

#### Scenario: Newer row skipped
- **WHEN** the only newer row of the same name is `SKIPPED` or `NEUTRAL`
- **THEN** the last line is `REFUSED:` and names the check
