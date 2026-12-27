## ADDED Requirements

### Requirement: Main session waits for the batch
The `autobuild` skill SHALL tell the main session to run `pr-wait-settled <owner/repo> <pr>...` with `run_in_background` once for the batch after the `implementer` agents hand back `CI: pending`, to run it again with `run_in_background` on a `pending:` line, and to send a fresh `implementer` for a red PR with the PR, its worktree, its head, the red check names and the PR's BLOCK count so far, at most 3 fix runs per PR. It SHALL tell the main session not to retry on exit 2 and to report those PRs as unwatched with the stderr line. It SHALL NOT tell an implementer to wait for CI, and its early hand-back conditions SHALL NOT include failing checks.

#### Scenario: Red PR in a batch
- **WHEN** the watcher reports `red:` for a PR
- **THEN** the main session sends a fresh `implementer` fix run for that PR and waits again
