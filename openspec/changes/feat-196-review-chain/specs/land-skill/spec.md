## ADDED Requirements

### Requirement: Review chain verdict
`land.sh check --verdict` SHALL accept, in place of one `Review scope: full` verdict of the head, a chain given as several `--verdict` files or as one chain file whose first line is `Review chain:` and whose other lines are paths (relative to the chain file). The first link SHALL end `Review scope: full` and `VERDICT: PASS`. Each later link SHALL end `VERDICT: PASS`, carry `Review scope: delta since <sha>` where `<sha>` equals the previous link's `Reviewed head:`, and carry a line `Reviewer model:` naming an Opus model (`opus` or `claude-opus-*`). The last link's `Reviewed head:` SHALL equal the PR head, and every link's head SHALL be an ancestor of it per the GitHub compare API. `check` SHALL refuse with a reason: a link that is not PASS, a BLOCK verdict of the same PR in `$HOME/.claude/verdicts` whose head is not an ancestor of the first link's head (a BLOCK restarts the chain from a new full review), a gap or a base that is not the previous head, a head that is not an ancestor of the PR head or not newer than the previous link, a delta whose changed files include a path whose tier is not auto or a workflow or action path, a delta that GitHub lists with 300 or more files, a compare that fails, a delta without an Opus `Reviewer model:` line, and a chain of more than 5 links. A single verdict file SHALL be judged exactly as before. `land.sh chain <owner/repo> <pr> <sha> <verdict>...` SHALL run the same check and print `chain ok` and one `file: <path>` line per link, or `REFUSED: <reason>` with exit 1.

#### Scenario: Valid chain
- **WHEN** a full PASS and two delta PASS links are given, each base equal to the previous head, each on Opus, the last on the PR head, touching only auto paths
- **THEN** `check` continues as with a full verdict on the head

#### Scenario: Forged base
- **WHEN** a delta link names a base other than the previous link's head
- **THEN** `check` refuses naming the gap

#### Scenario: BLOCK in the chain
- **WHEN** any link after the first is `VERDICT: BLOCK`
- **THEN** `check` refuses and says a new full review is needed

#### Scenario: Guard path in a delta
- **WHEN** the files between two links include a veto or hold path
- **THEN** `check` refuses

#### Scenario: Single full verdict
- **WHEN** one full verdict on the head is given
- **THEN** the result is the same as before this change
