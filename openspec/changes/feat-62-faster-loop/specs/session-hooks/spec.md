## MODIFIED Requirements

### Requirement: Review path hint after PR creation
The `post-pr-create` PostToolUse hook SHALL tell the session how a new PR gets reviewed, and SHALL never add the `REVIEWED` label. When the review is a CI review, or the path is unknown, it SHALL also say how to refresh a review: when the PR body changed and the repo's review workflow lists the `edited` event, the edit alone refreshes it; when the body changed and `edited` is not listed, close and reopen the PR; when the body is unchanged and only coverage was red, `gh run rerun <review-run> --failed`.

#### Scenario: CI review present
- **WHEN** a `gh pr create` result contains a PR URL and the repo's workflows reference `claude-review`, found in the local checkout when its origin matches the PR repo, else through the GitHub API at the PR head
- **THEN** the context says CI `claude-review` applies `REVIEWED`, to wait with `gh pr checks <n> --watch`, to merge only on `REVIEWED` plus green checks, and never to add the label
- **AND** it gives the three refresh cases, each tied to its condition

#### Scenario: No CI review
- **WHEN** the workflows are readable and none reference `claude-review`
- **THEN** the context tells the agent to spawn one reviewer agent and leave `REVIEWED` and the merge to the user

#### Scenario: Review path unknown
- **WHEN** the workflows cannot be read
- **THEN** the context says the path is unknown and gives both options
- **AND** it gives the same three refresh cases

#### Scenario: Not a PR creation
- **WHEN** the command is not `gh pr create` or no PR URL is in the output
- **THEN** the hook prints nothing
