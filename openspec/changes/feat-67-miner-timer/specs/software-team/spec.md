## MODIFIED Requirements

### Requirement: Config-driven scheduler
`bin/team-schedule <print|install|remove|status>` SHALL target the scheduler named by `scheduler` in config: `systemd` (primary) writes user `dnw-team-dispatch`, `dnw-team-librarian` and `dnw-team-miner` service and timer units and enables the timers; `launchd` (secondary) writes and bootstraps three LaunchAgent plists; `cron` only prints three crontab lines and never edits the crontab; `auto` picks `launchd` on Darwin, else `systemd` when `systemctl --user` answers, else `cron`. Intervals SHALL come from `dispatch_every_minutes`, `librarian_at` and `miner_at` (local `HH:MM`, default `03:30`). `print` SHALL write the units to stdout and change nothing. The dispatch timer SHALL be monotonic (`OnActiveSec` then `OnUnitActiveSec`); the librarian timer SHALL use a daily `OnCalendar` and the miner timer a weekly one on Sunday (`OnCalendar=Sun *-*-* <miner_at>:00`, launchd `Weekday` 0, cron day-of-week 0), both with `Persistent=true` on systemd. The dispatch unit SHALL let detached engineer runs outlive the tick (`KillMode=process` on systemd, `AbandonProcessGroup` on launchd). Units SHALL set `TEAM_CONFIG_DIR` explicitly. `install` SHALL refuse, before it writes anything, when `team-dispatch`, `team-librarian` or `team-miner` is missing or not executable next to it, and SHALL be idempotent, so a host that has only the dispatch and librarian timers gets the miner's and nothing else changes. On systemd it SHALL print a hint to enable lingering when it is off, and SHALL NOT run privileged commands. Switching hosts SHALL need only a config change.

#### Scenario: systemd print
- **WHEN** `scheduler` is `systemd`, `dispatch_every_minutes` is 10, `librarian_at` is `02:30` and `miner_at` is `03:30`
- **THEN** `print` shows a dispatch timer with `OnUnitActiveSec=10min` and no `OnCalendar`, a dispatch service with `KillMode=process`, a librarian timer with `OnCalendar=*-*-* 02:30:00` and `Persistent=true`, and a miner timer with `OnCalendar=Sun *-*-* 03:30:00` and `Persistent=true`, and no file is written

#### Scenario: launchd install
- **WHEN** `scheduler` is `launchd` and `install` runs
- **THEN** three plists are written under `~/Library/LaunchAgents`, the miner's with `Weekday` 0, and `launchctl bootstrap` is called for each

#### Scenario: Same config, other host
- **WHEN** the same config with `scheduler` `auto` is used on Linux with systemd and on macOS
- **THEN** systemd units are produced on Linux and launchd plists on macOS, with the same intervals

#### Scenario: cron lines
- **WHEN** `scheduler` is `cron`, `librarian_at` is `02:30` and `miner_at` is `03:30`
- **THEN** `print` shows a librarian line `30 2 * * *` and a miner line `30 3 * * 0`, and the crontab is never read or written

#### Scenario: Host with the first two timers
- **WHEN** the dispatch and librarian units are already installed and `install` runs on systemd
- **THEN** those four files are reported unchanged, the two miner files are written, and `enable --now` names all three timers

#### Scenario: Miner script missing
- **WHEN** `team-miner` is not executable next to `team-schedule` and `install` runs
- **THEN** it exits 1 naming that script, writes no unit and enables no timer

### Requirement: Next scheduled run
`bin/team-schedule next` SHALL print the next dispatcher tick, the next librarian run and the next miner run as exactly one JSON object on stdout: `scheduler` (`systemd`, `launchd` or `cron`), `dispatch`, `librarian` and `miner` (ISO-8601 UTC strings ending in `Z`, or null) and `unknown` (an object giving a reason for each null). It SHALL read the installed schedule itself, never `config.json`: systemd `list-timers`, the `StartCalendarInterval` of a loaded launchd agent's plist (`Hour` and `Minute`, and `Weekday` for the miner), or the schedule fields of an uncommented `crontab -l` line (a crontab that does not exist is empty; any other `crontab -l` failure exits 1 with its reason). The miner time SHALL be the next local time of day on the installed weekday, still on that local time across a daylight-saving change. Every null time SHALL carry its reason under `unknown.<key>`, so a consumer can always show why a time is missing. It SHALL change nothing, and SHALL NOT guess a time: when no team timer is installed it SHALL print nothing on stdout, say so on stderr and exit 1. On launchd `dispatch` SHALL be null because launchd does not expose the next interval fire; when only the dispatch agent is loaded no time is known and it SHALL exit 1 saying so, not that nothing is installed. Local times (`librarian_at`, `miner_at`, cron hours) SHALL be converted from the host's zone to UTC.

Example:

```json
{"scheduler":"systemd","dispatch":"2026-12-23T03:40:00Z","librarian":"2026-12-23T15:30:00Z","miner":"2026-12-26T16:30:00Z","unknown":{}}
```

#### Scenario: systemd timers installed
- **WHEN** `systemctl --user list-timers` reports the dispatch, librarian and miner timers with a next time
- **THEN** `dispatch`, `librarian` and `miner` are those times in UTC, `unknown` is empty and the exit is 0

#### Scenario: Miner timer missing
- **WHEN** the dispatch and librarian timers are installed and the miner timer is not
- **THEN** `miner` is null, `unknown.miner` says why, and the exit is 0

#### Scenario: No timer installed
- **WHEN** no team timer, loaded agent or cron line exists
- **THEN** stdout is empty, stderr says no team timer is installed and the exit is 1

#### Scenario: launchd dispatch unknown
- **WHEN** the scheduler is launchd and all three agents are loaded
- **THEN** `librarian` is the next `librarian_at`, `miner` is the next `miner_at` that falls on Sunday, `dispatch` is null and `unknown.dispatch` says launchd does not expose it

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

## ADDED Requirements

### Requirement: Last miner run in status
`bin/team-status` SHALL print one line for the last miner run after the librarian line, from the newest `$TEAM_STATE_DIR/miner/<YYYY-MM-DD>.json` record that `team-miner` wrote, without calling `gh` or `claude`: `miner  <date>  <status>  candidates=<n> classes=<n> filed=<n> commented=<n> dropped=<n> withheld=<n>`, with the record's summary when its status is `failed`. With no record it SHALL print `miner  none yet`. Other files in that directory (`ledger.json`, `candidates.ndjson`, `last-good.json`, logs) SHALL NOT count as a run. An unreadable record SHALL be named on stderr and make the exit 1, and the rest of the report SHALL still print. `--json` SHALL not print the line.

#### Scenario: A finished run
- **WHEN** the miner directory holds `2026-12-20.json` and `2026-12-27.json` with status `done`, 153 candidates and 3 filed
- **THEN** the line starts `miner  2026-12-27  done` and shows `candidates=153` and `filed=3`

#### Scenario: A failed run
- **WHEN** the newest record has status `failed` and a summary
- **THEN** the line shows `failed` and the summary text, and the exit is 0

#### Scenario: Never run
- **WHEN** no miner record exists, only `ledger.json`
- **THEN** the line is `miner  none yet`

#### Scenario: Unreadable record
- **WHEN** the newest record is not a JSON object
- **THEN** stderr names the file, the exit is 1 and the other lines are still printed
