## ADDED Requirements

### Requirement: Raw Proof in builder PRs
The skill SHALL direct each builder agent to paste, for every tool its Proof summary line names, `$ <command>`, the command's full output and `(exit N)`, and to claim in the summary only what that output shows, noting counts that differ when run as root.

#### Scenario: Summary names lint
- **WHEN** a builder's Proof summary says lint is clean
- **THEN** the PR body contains the lint command, its full output and its exit code
