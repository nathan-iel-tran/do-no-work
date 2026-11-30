## ADDED Requirements

### Requirement: Review pin bump gates
The PRs `review-pin-bump` opens SHALL pass the fleet's own gates. It SHALL NOT write a comment on the `uses:` line and SHALL remove a trailing comment already there when it rewrites the SHA. When the repo has a `CHANGELOG.md` (read with the raw media type, written as JSON on stdin and never as an argv value) it SHALL add one line `- chore-N: \`claude-review\` caller pinned to do-no-work <short>.` under the first heading containing `Unreleased`, else the first `## ` heading, else at the end, with N one above the highest `chore-N` in the file, and SHALL title the commit and PR `[chore-N] ci: bump claude-review to do-no-work <short>`; without a CHANGELOG the prefix SHALL be `[NO-TICKET]`. The PR body SHALL have exactly the sections `## What`, `## Why` (its first line the ID: `chore-N`, or `NO-TICKET`), `## Proof`, `## Risk + rollback` and `## Checklist`; `## Proof` SHALL be a summary line plus, in `<details><summary>Full output</summary>`, the first line of the target commit message read from the source repo and the occurrence counts of the new SHA (2) and old SHA (0) in the caller. A repo that is archived SHALL be reported `skip(archived)` before any read or write. Refreshing an open PR SHALL also update its title and body, and SHALL NOT add a second CHANGELOG line for the same short SHA.

#### Scenario: No comment on the uses line
- **WHEN** the caller's `uses:` line has a trailing comment, or has none
- **THEN** the written line ends at the SHA

#### Scenario: CHANGELOG entry
- **WHEN** the repo's CHANGELOG has `## [Unreleased]` and a highest `chore-12`
- **THEN** one `chore-13` line is added under that heading, the commit and PR are titled `[chore-13] ...`, and the PR `## Why` starts with `chore-13`

#### Scenario: Large CHANGELOG
- **WHEN** the CHANGELOG is over 1 MB
- **THEN** it is read with the raw media type, every old line is kept, and the write sends the content in a JSON body on stdin

#### Scenario: No CHANGELOG
- **WHEN** the repo has no `CHANGELOG.md`
- **THEN** no CHANGELOG write is made and the title prefix is `[NO-TICKET]`

#### Scenario: Archived repo
- **WHEN** the repo is archived
- **THEN** the result is `skip(archived)`, the exit status is unaffected, and nothing is read or written

#### Scenario: Idempotent refresh
- **WHEN** the pin branch's CHANGELOG already holds the entry for this short SHA
- **THEN** no CHANGELOG write is made and no second line is added
- **AND** when the branch needed any write, the open PR's title and body are updated
