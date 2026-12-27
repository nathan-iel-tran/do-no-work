## ADDED Requirements

### Requirement: Investigator watches CI for its batch
After builders hand back `CI: pending`, the investigator SHALL run `pr-wait-settled` once for the whole batch in the foreground with a 270 s timeout under a Bash `timeout` of 300000 (a subagent's prompt cache lasts 5 minutes), calling it again on `pending`. A red PR SHALL get a fresh foreground `implementer` on the same worktree with the PR, its head and the red check names, at most 3 fix runs per PR; after the third the PR is reported red as it stands. The `needs review` flow is unchanged.

#### Scenario: Red PR
- **WHEN** the watcher reports `red:` for a PR
- **THEN** the investigator spawns a fresh foreground `implementer` fix run on that worktree, up to 3 per PR

#### Scenario: Still pending
- **WHEN** the watcher exits 1 with `pending:`
- **THEN** the investigator runs it again
