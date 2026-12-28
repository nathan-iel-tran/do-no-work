## Why
Issue #123: `team-schedule next` ignores the daily gc timer that `team-schedule install` now enables, so a consumer such as team-watch cannot show when the worktree gc runs. A host with only the gc timer, or the launchd dispatch agent plus gc, also exits 1 with a false "nothing installed" message if gc were not counted.

## What Changes
- `next` prints one more key, `gc` (ISO-8601 UTC or null), and gives the reason under `unknown.gc` when null: `dnw-team-gc.timer has no next run; run team-schedule install` on systemd, `dev.do-no-work.team-gc is not loaded; run team-schedule install` on launchd, `no team-dispatch --gc line in the crontab; run team-schedule install` on cron.
- The gc timer counts as a team timer whose time is known: `next` exits 1 only when none of dispatch, librarian, miner or gc has a time, on systemd, launchd and cron alike.
- A cron gc line is still never read as the dispatcher line.

## Impact
- Affected spec: `software-team` (modifies "Next scheduled run", from `feat-171-team-watch-flags` and `feat-67-miner-timer`, and "Daily worktree gc", from `feat-174-team-gc-timer`, whose clause that `next` ignores gc is replaced).
- Archive order: `feat-171-team-watch-flags`, `feat-67-miner-timer` and `feat-174-team-gc-timer` first; archiving this change before them fails with the requirement not found.
- Affected code: `bin/team-schedule`, `tests/team_schedule_next_test.sh`, `docs/scripts.md`.
