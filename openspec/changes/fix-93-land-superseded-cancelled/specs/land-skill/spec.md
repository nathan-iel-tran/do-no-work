## ADDED Requirements

### Requirement: Superseded cancelled checks in land check
`land.sh check` SHALL NOT count a check whose conclusion is `CANCELLED` when another check on the head with the same non-empty workflow name has a higher run id, parsed from `/actions/runs/<id>` in the details URL of both checks. This is in addition to the rule that a cancelled check does not count when a check with the same name and workflow succeeded. The checks of the newer run SHALL be judged as any other check: pending, failing and cancelled ones with no newer run still count. A cancelled check with no newer run of its workflow, with no workflow name or with no parseable run id SHALL still refuse.

#### Scenario: Cancelled matrix job replaced by a renamed job of a newer run
- **WHEN** `claude-review / second-analyze` is `CANCELLED` in run 100 and run 200 of the same workflow reports `claude-review / second-analyze (b1, 13)` as `SUCCESS`
- **THEN** the cancelled check is not named as red

#### Scenario: Cancelled check with no newer run
- **WHEN** a `CANCELLED` check has no check of its workflow with a higher run id
- **THEN** the last line is `REFUSED:` and names the check

#### Scenario: Newer run of another workflow
- **WHEN** a `CANCELLED` check's run is older only than a run of a different workflow
- **THEN** the last line is `REFUSED:` and names the check
