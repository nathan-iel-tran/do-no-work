## Why
Issue #175: a failed or blocked run that left commits or dirty files could not restart. `team-dispatch` sent every relabelled issue through `safe-worktree-remove`, which refuses unpushed commits and uncommitted changes, so `team-watch#32` failed three runs in a row with "stale worktree cannot be removed" and its work sat stranded.

## What Changes
- When an issue is claimed again and its run record is `failed` or `blocked`, a worktree that holds commits beyond the default branch head or uncommitted files is kept and the engineer starts in it, told to continue from what is there.
- A clean worktree, and any record that is not `failed` or `blocked`, still goes through `safe-worktree-remove` and gets a fresh run.
- The kept worktree passes the same git config check as any other resumed worktree before the engineer starts.

## Impact
- Affected spec: `software-team`.
- Affected code: `bin/team-dispatch`, `tests/team_dispatch_keep_test.sh`.
- No new installed file, so no installer change.
