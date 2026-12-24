## MODIFIED Requirements

### Requirement: Review path hint after PR creation
The `post-pr-create` PostToolUse hook SHALL tell the session how a new PR gets reviewed and merged. It SHALL never add the `REVIEWED` label itself. When the review is a CI review, or the path is unknown, it SHALL also say how to refresh a review: when the PR body changed and the repo's review workflow lists the `edited` event, the edit alone refreshes it and nothing is closed, reopened or rerun; when the body changed and `edited` is not listed, close and reopen the PR (a rerun replays the old body); when the body is unchanged and only coverage was red, `gh run rerun <review-run>` without `--failed`, because the model job is green and only the scoring job is red. In those two cases it SHALL also say that a red head gets a fix, never a bare merge of main.

#### Scenario: CI review present
- **WHEN** a `gh pr create` result contains a PR URL and the repo's workflows reference `claude-review`, found in the local checkout when its origin matches the PR repo, else through the GitHub API at the PR head
- **THEN** the context says:
  - CI `claude-review` applies `REVIEWED`
  - wait with `gh pr checks <n> --watch`
  - merge only on `REVIEWED` plus green checks
  - never add `REVIEWED` yourself to a PR that is not `needs-human`
  - a `needs-human` PR instead takes the independent-review path
  - the three review refresh cases, each tied to its condition
  - a red head gets a fix, never a bare merge of main

#### Scenario: No CI review
- **WHEN** the workflows are readable and none reference `claude-review`
- **THEN** the context tells the session to spawn one reviewer agent on the final head
- **AND** on PASS with every check green, in do-no-work it first runs `review-pass` to post the `independent-review` status
- **AND** on PASS with every check green, it adds `REVIEWED` and merges in separate calls with `--match-head-commit`
- **AND** it never merges a PR that is red, pending or BLOCKed

#### Scenario: Review path unknown
- **WHEN** the workflows cannot be read
- **THEN** the context says the path is unknown and gives both options
- **AND** it gives the same three review refresh cases

#### Scenario: Not a PR creation
- **WHEN** the command is not `gh pr create` or no PR URL is in the output
- **THEN** the hook prints nothing
