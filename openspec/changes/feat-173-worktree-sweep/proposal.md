## Why
Nobody removes a builder's worktree after its PR merges: the builder may not merge, and the session that merges moves on. On 26 Dec 2026 seven repos held 261 linked worktrees; 109 sat on a branch whose PR was merged and 34 pointed at a directory that no longer exists, so 143 (55%) were dead. Agents tried 51 removals in three days and 12 succeeded; three `git worktree remove --force` calls were denied by the permission classifier. Every stale worktree also adds its project skills to each new session's skill list.

## What Changes
- `safe-worktree-remove --sweep [--dry-run] [<repo-path>]` removes every linked worktree of a repo whose PR is merged and whose HEAD is the merged PR's head. It prunes worktrees whose directory is gone, asks GitHub once for the merged PRs, and keeps everything else untouched.
- Each candidate goes through the same refusals as the single-path mode (locked, uncommitted or untracked changes, a process using it); the checks are one function both modes call. Never `--force`.
- `--dry-run` removes and deletes nothing and prints `would remove`.
- `--help` and `-h` print usage and exit 0.
- The single-path mode and its messages do not change.

## Impact
- Affected spec: `pr-tooling`.
- Affected code: `bin/safe-worktree-remove`, `tests/safe_worktree_remove_test.sh`, `tests/help_flags_test.sh`, `docs/scripts.md`.
- No new installed file, so no installer change.
