## MODIFIED Requirements

### Requirement: Review path hint after PR creation
The `post-pr-create` PostToolUse hook SHALL tell the session how a new PR gets reviewed and merged. It SHALL never add the `REVIEWED` label itself, and it SHALL never tell the session to wait with `gh pr checks --watch`, which has no timeout.

#### Scenario: CI review present
- **WHEN** a `gh pr create` result contains a PR URL and the repo's workflows reference `claude-review`, found in the local checkout when its origin matches the PR repo, else through the GitHub API at the PR head
- **THEN** the context says:
  - CI `claude-review` applies `REVIEWED`
  - wait with `CI_WAIT_TIMEOUT=270 ci-wait <n> -R <owner/repo>`, calling it again on `timed out`
  - merge only on `REVIEWED` plus green checks
  - never add `REVIEWED` yourself to a PR that is not `needs-human`
  - a `needs-human` PR instead takes the independent-review path

#### Scenario: No CI review
- **WHEN** the workflows are readable and none reference `claude-review`
- **THEN** the context tells the session to spawn one reviewer agent on the final head
- **AND** on PASS with every check green, in any repo, it first runs `review-pass <owner/repo> <n> <head> <verdict-file> <reviewer-agent-id>` to post the `independent-review` status
- **AND** on PASS with every check green, it adds `REVIEWED` and merges in separate calls with `--match-head-commit`
- **AND** it never merges a PR that is red, pending or BLOCKed

#### Scenario: Review path unknown
- **WHEN** the workflows cannot be read
- **THEN** the context says the path is unknown and gives both options

#### Scenario: Not a PR creation
- **WHEN** the command is not `gh pr create` or no PR URL is in the output
- **THEN** the hook prints nothing
