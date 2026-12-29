## ADDED Requirements

### Requirement: Main session waits for the batch
The `autobuild` skill SHALL tell the main session to run `pr-wait-settled <owner/repo> <pr>...` with `run_in_background` once for the batch after the `implementer` agents hand back `CI: pending`, to run it again with `run_in_background` on a `pending:` line, and to send a fresh `implementer` for a red PR with the PR, its worktree, its head, the red check names and the PR's BLOCK count so far, at most 3 fix runs per PR. It SHALL tell the main session not to retry on exit 2 and to report those PRs as unwatched with the stderr line. It SHALL NOT tell an implementer to wait for CI, and its early hand-back conditions SHALL NOT include failing checks.

#### Scenario: Red PR in a batch
- **WHEN** the watcher reports `red:` for a PR
- **THEN** the main session sends a fresh `implementer` fix run for that PR and waits again

## MODIFIED Requirements

### Requirement: Review before push and single report
The skill SHALL direct each builder agent to plan then implement test-first, run the targeted suites, `pr-size local` and an independent reviewer on the local diff in parallel before pushing, push only after that review passes, end at the push with `CI: pending` without waiting for CI, and report once at that point.

#### Scenario: Builder finishes a round
- **WHEN** a builder has a local commit
- **THEN** it pushes only after the local-diff review passes and reports at the push with CI pending
