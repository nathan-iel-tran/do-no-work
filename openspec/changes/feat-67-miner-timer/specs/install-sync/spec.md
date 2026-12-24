## MODIFIED Requirements

### Requirement: Doctor report
`dnw-doctor` SHALL print one finding per line as a status (`ok`, `warn` or `fail`), an area, and a detail, with an indented `fix:` line under any finding that has a remedy. The areas SHALL be `installed`, `overlay`, `settings`, `identity`, `shell`, `tools` and `team`. It SHALL be read-only and SHALL exit 1 when any finding is `fail`, otherwise 0 (warnings do not fail). `--json` SHALL emit one array of objects with `status`, `area`, `detail` and `fix` instead of text, with the same exit code.

#### Scenario: Clean install
- **WHEN** the repo was installed into the home directory and the user's settings contain every hook and deny rule from `claude/settings.example.json`
- **THEN** the output has `ok` lines for `installed`, `settings`, `identity` and `shell`, none of those areas has a `warn` or `fail` line, and the exit code is 0

#### Scenario: Missing installed file
- **WHEN** `~/.claude/hooks/stop-gate.sh` has been removed
- **THEN** a `fail installed missing ~/.claude/hooks/stop-gate.sh` finding with an `install.sh --no-deps` fix is printed and the exit code is 1

#### Scenario: Link points elsewhere or copy is stale
- **WHEN** an installed symlink targets a path other than the repo (or overlay) file, or an installed copy differs from its source
- **THEN** a `warn installed` finding names the file and the exit code stays 0
- **AND** for a stale copy the fix is `install.sh --no-deps --copy`

#### Scenario: JSON output
- **WHEN** the user runs `dnw-doctor --json` and the git identity is not set
- **THEN** stdout is a JSON array that includes an object with `status` `fail`, `area` `identity` and a non-empty `fix`, and the exit code is 1

#### Scenario: Bad invocation
- **WHEN** `dnw-doctor` is given an unknown flag, or a `--repo` directory with no `scripts/install-manifest.sh`
- **THEN** it prints an error and exits 2

## ADDED Requirements

### Requirement: Team timer check
When a team config exists (`$TEAM_CONFIG_DIR/config.json`, else `${XDG_CONFIG_HOME:-$HOME/.config}/do-no-work/team/config.json`) and `~/.local/bin/team-schedule` is executable, `dnw-doctor` SHALL run `team-schedule next` and report area `team`: an `ok` finding with the next librarian and miner times when both are known, otherwise a `warn` naming each timer with no next run (`librarian`, `miner`) with the fix `team-schedule install`. When `team-schedule next` fails it SHALL warn with the first line of its reason, skipping the status notice `team-schedule: scheduler <name> (auto)`; the fix SHALL be `team-schedule install` when the reason itself says to run `team-schedule install` (no team timer is installed, or only the launchd dispatch agent is loaded) and `team-schedule next` (to see the error) otherwise. It SHALL NOT report `dispatch`, which launchd cannot give, SHALL NOT change the schedule, and SHALL NOT fail the exit code. With no team config it SHALL print nothing for the area. `dnw-apply` SHALL surface the finding through the doctor summary it already prints, and SHALL NOT install the timers itself.

#### Scenario: No team config
- **WHEN** the home directory has no team config
- **THEN** no `team` finding is printed and `team-schedule` is never run

#### Scenario: Both timers scheduled
- **WHEN** a team config exists and `team-schedule next` reports a librarian and a miner time
- **THEN** one `ok team` finding names both times and nothing is warned

#### Scenario: Miner timer missing
- **WHEN** a team config exists and `team-schedule next` reports `miner` null
- **THEN** a `warn team` finding names `miner` with the fix `team-schedule install`, and the exit code stays 0

#### Scenario: No timer installed
- **WHEN** a team config exists and `team-schedule next` prints `scheduler systemd (auto)` and then, on exit 1, that no team timer is installed
- **THEN** a `warn team` finding carries the second line as its reason, not the notice, with the fix `team-schedule install`

#### Scenario: Schedule cannot be read
- **WHEN** a team config exists and `team-schedule next` fails for another reason, such as systemd older than 250 or an invalid config
- **THEN** a `warn team` finding carries its reason with the fix `team-schedule next`, not `team-schedule install`, and the exit code stays 0
