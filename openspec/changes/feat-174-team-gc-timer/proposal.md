## Why
Issue #177: no timer ever runs `team-dispatch --gc`, so the worktree and record of every closed issue stay, and `team-status` keeps listing closed issues. Only a hand-run `--gc` cleans up.

## What Changes
- `team-schedule` installs a daily gc job beside the dispatcher, librarian and miner: systemd `dnw-team-gc.{service,timer}`, launchd `dev.do-no-work.team-gc` and one crontab line, each running `team-dispatch --gc` at 04:30 local time.
- `team-dispatch --gc` already removes a worktree only through `safe-worktree-remove`, which refuses unpushed commits; a test now pins that the worktree and record stay and the refusal is reported with exit 1.
- A host installed earlier runs `team-schedule install` again to add the gc timer; the other units stay unchanged.

## Impact
- Affected spec: `software-team`.
- Affected code: `bin/team-schedule`, `tests/team_schedule_test.sh`, `tests/team_dispatch_handoff_test.sh`, `docs/scripts.md`, `docs/team.md`.
- No new installed file, so no installer change. `next` ignores the gc job, including the cron gc line, which is not read as the dispatcher line.
