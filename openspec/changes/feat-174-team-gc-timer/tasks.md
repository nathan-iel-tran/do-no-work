## 1. Daily gc
Files: `tests/team_schedule_test.sh`, `tests/team_dispatch_handoff_test.sh`, `bin/team-schedule`.
- [x] 1.1 Tests: gc units for systemd, launchd and cron; install, remove and status cover them; a host without the gc timer gets it; gc keeps a worktree with unpushed commits and reports it
- [x] 1.2 Add the gc units to `team-schedule`

## 2. Docs and checks
- [x] 2.1 `docs/scripts.md`, `docs/team.md`, changelog fragment
- [x] 2.2 `openspec validate --all --strict`, targeted suites, `pr-size local`
