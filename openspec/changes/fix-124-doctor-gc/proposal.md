## Why
The team gc timer (feat-174) can be missing while the librarian and miner timers are fine, and `dnw-doctor` then prints `ok team`. `team-schedule next` reports `gc` as null with a reason in that case, so the doctor can warn on it. Without the check, a host that never ran `team-schedule install` after the gc timer landed never gets its worktree and run-dir sweep, and nothing says so.

## What Changes
- `dnw-doctor` counts `gc` in the team timer check when `team-schedule next` has a `gc` key: a null `gc` warns and is named with the librarian and miner, with the fix `team-schedule install`; a known `gc` is added to the `ok` line.
- A `team-schedule next` that prints no `gc` key (an older script) is checked as before.
- A bare JSON `null` from `team-schedule next` warns for the librarian and miner instead of tripping the JSON-shape warning.
- `docs/scripts.md` dnw-doctor card names gc.

## Impact
- Depends on `fix-123-schedule-next-gc` (merged), which makes `team-schedule next` print `gc` and `unknown.gc`. Before it, `next` ignored the gc job and this check could not fire.
- Modified spec `install-sync`: Team timer check, which `feat-67-miner-timer` adds. Archive `feat-67-miner-timer` before this change.
- No hook, deny rule or guard file changes.
