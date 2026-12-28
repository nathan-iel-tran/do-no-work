## MODIFIED Requirements

### Requirement: Team timer check
When a team config exists (`$TEAM_CONFIG_DIR/config.json`, else `${XDG_CONFIG_HOME:-$HOME/.config}/do-no-work/team/config.json`) and `~/.local/bin/team-schedule` is executable, `dnw-doctor` SHALL run `team-schedule next` and report area `team`: an `ok` finding with the next librarian and miner times (and the gc time when `team-schedule next` reports a `gc` key) when all reported timers are known, otherwise a `warn` naming each timer with no next run (`librarian`, `miner`, and `gc` when its key is present and null) with the fix `team-schedule install`. When `team-schedule next` fails it SHALL warn with the first line of its reason, skipping the status notice `team-schedule: scheduler <name> (auto)`; the fix SHALL be `team-schedule install` when the reason itself says to run `team-schedule install` (no team timer is installed, or only the launchd dispatch agent is loaded) and `team-schedule next` (to see the error) otherwise. It SHALL NOT report `dispatch`, which launchd cannot give, SHALL NOT change the schedule, and SHALL NOT fail the exit code. With no team config it SHALL print nothing for the area. `dnw-apply` SHALL surface the finding through the doctor summary it already prints, and SHALL NOT install the timers itself.

#### Scenario: No team config
- **WHEN** the home directory has no team config
- **THEN** no `team` finding is printed and `team-schedule` is never run

#### Scenario: Both timers scheduled
- **WHEN** a team config exists and `team-schedule next` reports a librarian and a miner time and no `gc` key
- **THEN** one `ok team` finding names both times and nothing is warned

#### Scenario: Miner timer missing
- **WHEN** a team config exists and `team-schedule next` reports `miner` null
- **THEN** a `warn team` finding names `miner` with the fix `team-schedule install`, and the exit code stays 0

#### Scenario: Gc timer missing
- **WHEN** a team config exists and `team-schedule next` reports `gc` null with the librarian and miner known
- **THEN** a `warn team` finding names `gc` with the fix `team-schedule install`, no `ok team` finding is printed, and the exit code stays 0

#### Scenario: Gc timer scheduled
- **WHEN** a team config exists and `team-schedule next` reports a librarian, a miner and a gc time
- **THEN** one `ok team` finding names all three times and nothing is warned

#### Scenario: No gc key
- **WHEN** a team config exists and `team-schedule next` prints no `gc` key
- **THEN** the librarian and miner are checked as before and gc is neither named nor warned

#### Scenario: Output is a bare JSON null
- **WHEN** a team config exists and `team-schedule next` prints the JSON value `null`
- **THEN** a `warn team` finding names `librarian` and `miner` with the fix `team-schedule install`, not the not-JSON warning, and the exit code stays 0

#### Scenario: No timer installed
- **WHEN** a team config exists and `team-schedule next` prints `scheduler systemd (auto)` and then, on exit 1, that no team timer is installed
- **THEN** a `warn team` finding carries the second line as its reason, not the notice, with the fix `team-schedule install`

#### Scenario: Schedule cannot be read
- **WHEN** a team config exists and `team-schedule next` fails for another reason, such as systemd older than 250 or an invalid config
- **THEN** a `warn team` finding carries its reason with the fix `team-schedule next`, not `team-schedule install`, and the exit code stays 0
