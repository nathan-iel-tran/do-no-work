## ADDED Requirements

### Requirement: Detached runs start without a console
`team-security --detach` and `team-mechanic build|repair --detach` SHALL start the run through `team_spawn_detached` in `bin/team-lib.sh`: a `perl` launcher that calls `setsid`, ignores SIGHUP, points stdin at `/dev/null`, appends the run's output to its log, and returns after forking. It SHALL NOT use `nohup`, because macOS `nohup` exits with `can't detach from console: Inappropriate ioctl for device` when the caller has no console, as under a launchd daemon, and the run then never starts. When the launcher cannot start (no `perl`, `setsid`, `fork` or log-file failure) the script SHALL print the reason to stderr, exit 1 and NOT print that the run started.

#### Scenario: Caller without a console
- **WHEN** `nohup` on `PATH` fails with `nohup: can't detach from console: Inappropriate ioctl for device` and `team-mechanic build --detach '<description>'` runs
- **THEN** it exits 0 saying it started, and the run opens its PR and notifies the owner

#### Scenario: Launcher cannot start
- **WHEN** the launcher's `setsid` fails with `Operation not permitted`
- **THEN** `team-security --detach o/app` and `team-mechanic build --detach '<description>'` exit 1, print the reason, say the run could not be started, create no worktree and clone nothing
