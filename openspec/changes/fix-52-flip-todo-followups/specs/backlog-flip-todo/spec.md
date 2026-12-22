## ADDED Requirements

### Requirement: Flip only the leading tag
`flip-todo-on-merge.sh` SHALL change an open `- [ ]` line only when one of the PR's change IDs is the first token after the checkbox, as a whole token. It SHALL NOT change a line that carries the ID only later in its text. It SHALL NOT change a line whose leading ID is followed by `follow-up`, `follow-ups` or `evidence` (case-insensitive, with optional `:` or `,` between), because such lines record work the merged PR did not do.

#### Scenario: Follow-up and evidence lines
- **WHEN** the PR is `[feat-48]` and `TODO.md` has open lines `feat-48 follow-up: x`, `feat-48 follow-ups (out of scope): z` and `feat-48 evidence: y`
- **THEN** all three stay open

#### Scenario: Real line beside follow-ups
- **WHEN** the same `TODO.md` also has an open line `feat-48 thing`
- **THEN** only `feat-48 thing` becomes `- [x]`

#### Scenario: ID mentioned later in the line
- **WHEN** an open line reads `claude-review (feat-48 follow-up): y` and the PR is `[feat-48]`
- **THEN** the line stays open
