## ADDED Requirements

### Requirement: Engineer exit in status
`team-status --json` SHALL give every record `exit_code` and `exited`. When `$TEAM_STATE_DIR/runs/<key>.exit` holds a whole number, `exit_code` SHALL be that number and `exited` the file's modification time as UTC ISO-8601; otherwise both SHALL be `null`. It SHALL NOT guess an exit from the run log or the pid, and SHALL NOT write to the state directory.

#### Scenario: Normal end
- **WHEN** a running record has a dead pid and an `.exit` file holding `0`
- **THEN** its JSON has `exit_code` 0 and an `exited` time

#### Scenario: Vanished process
- **WHEN** a running record has a dead pid and no `.exit` file
- **THEN** `exit_code` and `exited` are `null`

#### Scenario: Unreadable exit file
- **WHEN** the `.exit` file is empty or holds text
- **THEN** `exit_code` and `exited` are `null`
