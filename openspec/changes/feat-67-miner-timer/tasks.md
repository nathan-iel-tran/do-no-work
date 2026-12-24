## 1. Config key
Files: `tests/team_lib_test.sh`, `bin/team-lib.sh`, `examples/team/config.json`.
- [x] 1.1 Tests: `miner_at` defaults to 03:30; hour 25, a missing colon and a number are rejected
- [x] 1.2 Add `miner_at` to the defaults and the checks

## 2. Miner timer in team-schedule
Files: `tests/team_schedule_test.sh`, `bin/team-schedule`.
- [x] 2.1 Tests: print, install, rerun, remove, status and the missing-script refusal on systemd, launchd and cron; intervals from config; a host that has only the first two timers
- [x] 2.2 Add the miner units, plist and crontab line, and `team-miner` to the script check

## 3. Miner in next
Files: `tests/team_schedule_next_test.sh`, `bin/team-schedule`.
- [x] 3.1 Tests: systemd, launchd (weekday, zone) and cron (weekday field, commented line, range, 7 as Sunday) give a miner time; a missing miner timer is null with a reason; a miner-only host succeeds
- [x] 3.2 Implement weekly next for the three schedulers

## 4. Last run in status
Files: `tests/team_status_test.sh`, `bin/team-status`.
- [x] 4.1 Tests: no record, newest record wins, failed record shown, helper files ignored, escape bytes flattened, unreadable record exits 1
- [x] 4.2 Print the miner line after the librarian line

## 5. Doctor check
Files: `tests/doctor_test.sh`, `bin/dnw-doctor`.
- [x] 5.1 Tests: no team config prints nothing and runs nothing; both timers ok; miner missing warns with the fix; no timer installed warns; config error warns without the install fix; json shape; `TEAM_CONFIG_DIR`
- [x] 5.2 Implement the check

## 6. Docs
- [x] 6.1 `docs/scripts.md` (team-schedule, team-status, team-miner, dnw-doctor), `docs/team.md`, `docs/config.md`, `docs/install.md`, changelog fragment, TODO
- [x] 6.2 `openspec validate --all --strict`, shellcheck, targeted suites, `./tests/run-all.sh`, `pr-size local`
- [ ] 6.3 Archive `feat-171-team-watch-flags` before this change: this change modifies a requirement that change adds
