## ADDED Requirements

### Requirement: One push per round
The skill SHALL direct builders to batch a round's fixes and its Proof update into one push, and not to push while their own checks are still running unless the head they would replace is already known red.

#### Scenario: Fixes and Proof ready together
- **WHEN** a builder has fixes and an updated Proof
- **THEN** they go out in one push

### Requirement: A red head gets a fix
The skill SHALL say that a red head gets a fix and never a bare merge of main, and that main is merged in only when it moved and the head is green or the merge is itself the fix.

#### Scenario: Red head and main moved
- **WHEN** a head is red and main has moved
- **THEN** the builder reads the failing suite and fixes it instead of merging main

### Requirement: Refresh a review by what changed
The skill SHALL say how to refresh a CI review: when the PR body changed and the repo's review workflow lists the `edited` event, the edit alone refreshes it and nothing is closed, reopened or rerun; when the body changed and `edited` is not listed, close and reopen the PR, because a rerun replays the old payload; when the body is unchanged and only coverage was red, `gh run rerun <review-run>` without `--failed`, because the model job is green and only the scoring job is red.

#### Scenario: Body edited where edited is listed
- **WHEN** the Proof in the PR body changes and the review workflow lists `edited`
- **THEN** the skill says to do nothing more

#### Scenario: Coverage-only red
- **WHEN** the body is unchanged and only coverage was red
- **THEN** the skill says to rerun the review run, not only its failed jobs
