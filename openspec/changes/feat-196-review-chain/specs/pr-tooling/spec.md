## ADDED Requirements

### Requirement: Review chain in review-pass
`bin/review-pass <owner/repo> <pr> <sha> <verdict>... <reviewer-agent-id>` SHALL accept several verdict files or a chain file, and SHALL validate them with `land.sh chain` (`$HOME/.claude/skills/land/land.sh`) under the same rules as the land skill. This requirement SHALL replace the rule that every verdict file passed to `review-pass` ends `Review scope: full` only for a chain; a single verdict file keeps that rule. It SHALL post nothing when the chain is refused or `land.sh` is missing, and otherwise post every link in the PR comment and one `independent-review` status on the head. The reviewer card's delta reports SHALL carry a `Reviewer model:` line before the `Review scope:` line.

#### Scenario: Valid chain
- **WHEN** a valid chain ending on the PR head is given
- **THEN** `review-pass` posts the comment and the status

#### Scenario: Refused chain
- **WHEN** a link is a BLOCK, has a wrong base or is not on Opus
- **THEN** `review-pass` exits 1 and posts nothing

#### Scenario: Single full verdict
- **WHEN** one full verdict file is given
- **THEN** `review-pass` behaves as before
