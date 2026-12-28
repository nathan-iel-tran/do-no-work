## MODIFIED Requirements

### Requirement: Next scheduled run
`bin/team-schedule next` SHALL print the next dispatcher tick, the next librarian run, the next miner run and the next worktree gc run as exactly one JSON object on stdout: `scheduler` (`systemd`, `launchd` or `cron`), `dispatch`, `librarian`, `miner` and `gc` (ISO-8601 UTC strings ending in `Z`, or null) and `unknown` (an object giving a reason for each null). It SHALL read the installed schedule itself, never `config.json`: systemd `list-timers`, the `StartCalendarInterval` of a loaded launchd agent's plist (`Hour` and `Minute`, and `Weekday` for the miner), or the schedule fields of an uncommented `crontab -l` line (a crontab that does not exist is empty; any other `crontab -l` failure exits 1 with its reason). A cron line that runs `team-dispatch --gc` SHALL be read as the gc line and never as the dispatcher line. The miner time SHALL be the next local time of day on the installed weekday, still on that local time across a daylight-saving change. Every null time SHALL carry its reason under `unknown.<key>`, so a consumer can always show why a time is missing; a null `gc` SHALL say `run team-schedule install`. It SHALL change nothing, and SHALL NOT guess a time. The gc timer SHALL count as a team timer whose time is known: when none of the dispatcher, librarian, miner and gc timers is installed it SHALL print nothing on stdout, say so on stderr and exit 1, and a host with only the gc timer SHALL print its time. On launchd `dispatch` SHALL be null because launchd does not expose the next interval fire; when only the dispatch agent is loaded no time is known and it SHALL exit 1 saying so, not that nothing is installed. Local times (`librarian_at`, `miner_at`, cron hours) SHALL be converted from the host's zone to UTC.

#### Scenario: gc reported
- **WHEN** the gc timer is installed
- **THEN** `next` prints its time under `gc`

#### Scenario: gc missing
- **WHEN** the gc timer is not installed and another team timer is
- **THEN** `gc` is null and `unknown.gc` is the reason with `run team-schedule install`

#### Scenario: Only gc installed
- **WHEN** only the gc timer is installed, on systemd, launchd or cron
- **THEN** `next` prints its time under `gc`, null for the others with their reasons, and exits 0

#### Scenario: Only dispatch and gc on launchd
- **WHEN** the dispatch and gc agents are loaded and no other
- **THEN** `next` prints the gc time, `dispatch` null with its reason, and exits 0
