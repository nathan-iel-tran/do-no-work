## 1. next reports gc
Files: `tests/team_schedule_next_test.sh`, `bin/team-schedule`.
- [x] 1.1 Tests: `gc` time and exact `unknown.gc` reason on systemd, launchd and cron; gc alone is a known time on all three
- [x] 1.2 Add `gc` to `next` and count it in the no-timer checks

## 2. Docs and checks
- [x] 2.1 `docs/scripts.md`, usage and header of `bin/team-schedule`, changelog fragment
- [x] 2.2 `openspec validate fix-123-schedule-next-gc --strict`, targeted suites
