## MODIFIED Requirements

### Requirement: Daily worktree gc
`bin/team-schedule` SHALL install, next to the dispatcher, librarian and miner jobs, a daily job at 04:30 local time that runs `team-dispatch --gc`: on systemd the units `dnw-team-gc.service` and `dnw-team-gc.timer` (`OnCalendar=*-*-* 04:30:00`, `Persistent=true`, default kill mode), on launchd the agent `dev.do-no-work.team-gc` with a daily `StartCalendarInterval`, and on cron one printed line. `install` SHALL enable the gc timer with the others, `remove` SHALL disable and delete it, and `status` SHALL list it; `next` SHALL report the gc job under `gc`, and a crontab gc line SHALL never be read as the dispatcher line; a host that has the other timers SHALL gain it on the next `install` with the other units unchanged. `team-dispatch --gc` SHALL never remove a worktree that holds commits that are not pushed, not on the default branch and not in a merged PR: it SHALL keep the worktree and its run record, report the refusal on stderr and exit 1.

#### Scenario: systemd print
- **WHEN** `scheduler` is `systemd` and `print` runs
- **THEN** it shows `dnw-team-gc.service` with `ExecStart` running `<bin dir>/team-dispatch --gc` and `dnw-team-gc.timer` with `OnCalendar=*-*-* 04:30:00` and `Persistent=true`

#### Scenario: Earlier host
- **WHEN** a systemd host has the dispatch, librarian and miner units and not the gc units, and `install` runs
- **THEN** only the two gc units are written and `enable --now` names the gc timer

#### Scenario: Unpushed commits
- **WHEN** an issue is closed and its worktree holds a commit that is not pushed
- **THEN** `team-dispatch --gc` keeps the worktree and the record, names the worktree on stderr with the refusal and exits 1

#### Scenario: Cron gc line is not the dispatcher
- **WHEN** the crontab holds the gc line and no uncommented dispatcher line
- **THEN** `next` reports no dispatch time and gives the reason under `unknown.dispatch`

### Requirement: Next scheduled run
`bin/team-schedule next` SHALL print the next dispatcher tick, the next librarian run, the next miner run and the next worktree gc run as exactly one JSON object on stdout: `scheduler` (`systemd`, `launchd` or `cron`), `dispatch`, `librarian`, `miner` and `gc` (ISO-8601 UTC strings ending in `Z`, or null) and `unknown` (an object giving a reason for each null). It SHALL read the installed schedule itself, never `config.json`: systemd `list-timers`, the `StartCalendarInterval` of a loaded launchd agent's plist (`Hour` and `Minute`, and `Weekday` for the miner), or the schedule fields of an uncommented `crontab -l` line (a crontab that does not exist is empty; any other `crontab -l` failure exits 1 with its reason). A cron line that runs `team-dispatch --gc` SHALL be read as the gc line and never as the dispatcher line. The miner time SHALL be the next local time of day on the installed weekday, still on that local time across a daylight-saving change. Every null time SHALL carry its reason under `unknown.<key>`, so a consumer can always show why a time is missing; a null `gc` SHALL say `run team-schedule install`. It SHALL change nothing, and SHALL NOT guess a time. The gc timer SHALL count as a team timer whose time is known: when none of the dispatcher, librarian, miner and gc timers is installed it SHALL print nothing on stdout, say so on stderr and exit 1, and a host with only the gc timer SHALL print its time. On launchd `dispatch` SHALL be null because launchd does not expose the next interval fire; when only the dispatch agent is loaded no time is known and it SHALL exit 1 saying so, not that nothing is installed. Local times (`librarian_at`, `miner_at`, cron hours) SHALL be converted from the host's zone to UTC.

Example:

```json
{"scheduler":"systemd","dispatch":"2026-12-23T03:40:00Z","librarian":"2026-12-23T15:30:00Z","miner":"2026-12-26T16:30:00Z","gc":"2026-12-24T04:30:00Z","unknown":{}}
```

#### Scenario: systemd timers installed
- **WHEN** `systemctl --user list-timers` reports the dispatch, librarian, miner and gc timers with a next time
- **THEN** `dispatch`, `librarian`, `miner` and `gc` are those times in UTC, `unknown` is empty and the exit is 0

#### Scenario: Miner timer missing
- **WHEN** the dispatch and librarian timers are installed and the miner timer is not
- **THEN** `miner` is null, `unknown.miner` says why, and the exit is 0

#### Scenario: gc timer missing
- **WHEN** the gc timer is not installed and another team timer is
- **THEN** `gc` is null and `unknown.gc` is the reason with `run team-schedule install`

#### Scenario: Only gc installed
- **WHEN** only the gc timer is installed, on systemd, launchd or cron
- **THEN** `next` prints its time under `gc`, null for the others with their reasons, and exits 0

#### Scenario: No timer installed
- **WHEN** no team timer, loaded agent or cron line exists
- **THEN** stdout is empty, stderr says no team timer is installed and the exit is 1

#### Scenario: launchd dispatch unknown
- **WHEN** the scheduler is launchd and all four agents are loaded
- **THEN** `librarian` is the next `librarian_at`, `miner` is the next `miner_at` that falls on Sunday, `gc` is the next 04:30, `dispatch` is null and `unknown.dispatch` says launchd does not expose it

#### Scenario: Only dispatch and gc on launchd
- **WHEN** the dispatch and gc agents are loaded and no other
- **THEN** `next` prints the gc time, `dispatch` null with its reason, and exits 0

#### Scenario: cron lines present
- **WHEN** `crontab -l` holds the team-dispatch line `*/10 * * * *` and the team-miner line `30 3 * * 0`
- **THEN** `dispatch` is the next UTC time whose local minute is a multiple of 10, no later than 10 minutes away, and `miner` is the next Sunday 03:30 local time in UTC

#### Scenario: Config changed after install
- **WHEN** the timers were installed with `librarian_at` 02:30 and `config.json` now says 03:00
- **THEN** `librarian` is still the next 02:30 local time

#### Scenario: Commented or failing crontab
- **WHEN** the only team lines in `crontab -l` start with `#`, or `crontab -l` fails other than with no crontab
- **THEN** stdout is empty and the exit is 1, with the reason on stderr

#### Scenario: Non-UTC host
- **WHEN** the host zone is UTC+10:30 and the librarian line is `30 2 * * *`
- **THEN** `librarian` ends in `T16:00:00Z`

#### Scenario: Daylight saving on the miner's day
- **WHEN** the zone springs forward at 02:00 on a Sunday, the miner line is `30 23 * * 0` and now is the Wednesday before
- **THEN** `miner` is that Sunday at 23:30 local time, not skipped to the Monday

#### Scenario: Miner agent not loaded
- **WHEN** only the dispatch and librarian agents are loaded
- **THEN** `miner` is null and `unknown.miner` says the miner agent is not loaded
