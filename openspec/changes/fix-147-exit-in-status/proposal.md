## Why
team-watch shows "Stuck, process gone" for an engineer that has finished normally, until the next schedule tick closes the run (4 to 9 minutes on real jobs, team-watch issue 65). `team-status --json` says only `alive: false`, so a normal end and a crash look the same.

## What Changes
- `team-status --json` adds `exit_code` and `exited` to every record. They come from `runs/<key>.exit`, which the dispatcher's runner wrapper writes the moment the engineer process ends (the exit code, renamed into place), so the file's mtime is the end time. Both are `null` when the file is absent or does not hold a whole number: a process that vanished without it stays unknown.
- No change to `team-dispatch`: the file already exists and is removed only when the run is closed.

## Non-goals
- The text view is unchanged.
- No change to how runs are closed.

## Impact
- Specs: `software-team` gains "Engineer exit in status".
- Code: `bin/team-status`, `tests/team_status_exit_test.sh`, `docs/scripts.md`, `changelog.d/fix-147.md`.
