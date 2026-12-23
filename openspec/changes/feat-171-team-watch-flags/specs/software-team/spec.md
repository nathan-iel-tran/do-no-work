## ADDED Requirements

### Requirement: Machine-readable scope
`bin/team-status --scope-json` SHALL print the topic scope as exactly one JSON object on stdout and nothing else, with `topic` (the `allow_topic` string), `owners` (the configured owners), `repos` (the `owner/name` of every repo `team_repo_allowed` would accept, sorted), `truncated` (true when any owner's search reached the search limit) and `truncated_owners` (those owners, lower-case). It SHALL make one `gh search repos` call per owner, each bounded by a timeout (8 s, `TEAM_STATUS_GH_TIMEOUT`) well under the consumer's, SHALL remove its scratch directory on exit or when terminated and no per-issue call, SHALL NOT write any label, state or config file, and SHALL NOT be combined with `--json`, `--all` or `--coverage`. It SHALL exit 2 for a usage or config error and exit 1 with the reason on stderr and nothing on stdout when `allow_topic` is unset or an owner's search fails for any reason other than reaching the limit.

Example:

```json
{"topic":"claude-team","owners":["o"],"repos":["o/app","o/web"],"truncated":false,"truncated_owners":[]}
```

#### Scenario: Scope listed
- **WHEN** `allow_topic` is `claude-team` and the search for owner `o` returns `o/web`, `o/app` and the archived `o/old`
- **THEN** `repos` is `["o/app","o/web"]`, `truncated` is false and `gh search repos` ran once

#### Scenario: Truncated search
- **WHEN** one owner's search returns 1000 results
- **THEN** exit is 0, `truncated` is true, `truncated_owners` names that owner and `repos` holds only the other owners' repos

#### Scenario: Search fails
- **WHEN** `gh search repos` exits non-zero for an owner
- **THEN** stdout is empty, stderr names the owner and the exit is 1

#### Scenario: Search times out
- **WHEN** an owner's search runs longer than the timeout
- **THEN** stderr says `<owner>: gh search repos timed out after <n>s`, stdout is empty, the exit is 1 and no scratch directory is left

#### Scenario: Topic unset
- **WHEN** `allow_topic` is not set
- **THEN** exit is 1, stderr says the scope is every repo `allow_repos` allows and `gh` is never called

### Requirement: Next scheduled run
`bin/team-schedule next` SHALL print the next dispatcher tick and the next librarian run as exactly one JSON object on stdout: `scheduler` (`systemd`, `launchd` or `cron`), `dispatch` and `librarian` (ISO-8601 UTC strings ending in `Z`, or null), `miner` (always null, as `team-schedule` installs no miner timer) and `unknown` (an object giving a reason for each null). It SHALL read the installed schedule itself, never `config.json`: systemd `list-timers`, the `StartCalendarInterval` of a loaded launchd agent's plist, or the schedule fields of an uncommented `crontab -l` line (a crontab that does not exist is empty; any other `crontab -l` failure exits 1 with its reason). Every null time SHALL carry its reason under `unknown.<key>`, so a consumer can always show why a time is missing. It SHALL change nothing, and SHALL NOT guess a time: when no team timer is installed it SHALL print nothing on stdout, say so on stderr and exit 1. On launchd `dispatch` SHALL be null because launchd does not expose the next interval fire; when only the dispatch agent is loaded no time is known and it SHALL exit 1 saying so, not that nothing is installed. Local times (`librarian_at`, cron hours) SHALL be converted from the host's zone to UTC.

Example:

```json
{"scheduler":"systemd","dispatch":"2026-12-23T03:40:00Z","librarian":"2026-12-23T15:30:00Z","miner":null,"unknown":{"miner":"team-schedule installs no miner timer"}}
```

#### Scenario: systemd timers installed
- **WHEN** `systemctl --user list-timers` reports both timers with a next time
- **THEN** `dispatch` and `librarian` are those times in UTC and the exit is 0

#### Scenario: No timer installed
- **WHEN** no team timer, loaded agent or cron line exists
- **THEN** stdout is empty, stderr says no team timer is installed and the exit is 1

#### Scenario: launchd dispatch unknown
- **WHEN** the scheduler is launchd and both agents are loaded
- **THEN** `librarian` is the next `librarian_at`, `dispatch` is null and `unknown.dispatch` says launchd does not expose it

#### Scenario: cron lines present
- **WHEN** `crontab -l` holds the team-dispatch line `*/10 * * * *`
- **THEN** `dispatch` is the next UTC time whose local minute is a multiple of 10, no later than 10 minutes away

#### Scenario: Config changed after install
- **WHEN** the timers were installed with `librarian_at` 02:30 and `config.json` now says 03:00
- **THEN** `librarian` is still the next 02:30 local time

#### Scenario: Commented or failing crontab
- **WHEN** the only team lines in `crontab -l` start with `#`, or `crontab -l` fails other than with no crontab
- **THEN** stdout is empty and the exit is 1, with the reason on stderr

#### Scenario: Non-UTC host
- **WHEN** the host zone is UTC+10:30 and the librarian line is `30 2 * * *`
- **THEN** `librarian` ends in `T16:00:00Z`

### Requirement: Docs point at team-watch
`docs/team.md` "Day to day" SHALL name team-watch (`https://github.com/nathan-iel-tran/team-watch`) as the read-only live view and name `team-status --scope-json` and `team-schedule next` as the commands it reads.

#### Scenario: Docs link
- **WHEN** `docs/team.md` is read
- **THEN** "Day to day" links the team-watch repo
