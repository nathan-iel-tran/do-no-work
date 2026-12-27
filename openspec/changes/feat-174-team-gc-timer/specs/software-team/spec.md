## ADDED Requirements

### Requirement: Daily worktree gc
`bin/team-schedule` SHALL install, next to the dispatcher, librarian and miner jobs, a daily job at 04:30 local time that runs `team-dispatch --gc`: on systemd the units `dnw-team-gc.service` and `dnw-team-gc.timer` (`OnCalendar=*-*-* 04:30:00`, `Persistent=true`, default kill mode), on launchd the agent `dev.do-no-work.team-gc` with a daily `StartCalendarInterval`, and on cron one printed line. `install` SHALL enable the gc timer with the others, `remove` SHALL disable and delete it, and `status` SHALL list it; `next` SHALL ignore the gc job, so a crontab gc line is never read as the dispatcher line; a host that has the other timers SHALL gain it on the next `install` with the other units unchanged. `team-dispatch --gc` SHALL never remove a worktree that holds commits that are not pushed, not on the default branch and not in a merged PR: it SHALL keep the worktree and its run record, report the refusal on stderr and exit 1.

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
