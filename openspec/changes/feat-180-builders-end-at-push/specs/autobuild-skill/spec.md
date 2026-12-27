## ADDED Requirements

### Requirement: Main session waits for the batch
The `autobuild` skill SHALL tell the main session to run `pr-wait-settled <owner/repo> <pr>...` with `run_in_background` once for the batch after the `implementer` agents hand back `CI: pending`, and to send a fresh `implementer` for a red PR with the PR, its worktree, its head and the red check names. It SHALL NOT tell an implementer to wait for CI.

#### Scenario: Red PR in a batch
- **WHEN** the watcher reports `red:` for a PR
- **THEN** the main session sends a fresh `implementer` fix run for that PR and waits again
