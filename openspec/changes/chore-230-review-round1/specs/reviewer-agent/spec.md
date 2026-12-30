## ADDED Requirements

### Requirement: Exhaustive full review
A `reviewer` first review (no last reviewed head, no earlier findings and no `Prior findings` field) SHALL work through the card's single `## Checklist` and report every finding in one pass, nits included (nits are low and go under `Notes`), each with `file:line`, what is wrong and a failure scenario (for a Checklist item with no runtime failure, such as a narration comment, the Checklist line it breaks). The checklist SHALL cover at least: every new branch or error path has a test that fails without it; spec deltas name any older requirement they replace or contradict; docs, the changelog fragment, README and TODO match the code; edge inputs (empty, non-ASCII or quoted paths, NaN or negative numbers, non-numeric environment values) are handled or rejected; the same bug class is checked at every call site, not only the one shown; no swallowed errors; no narration comments. The report SHALL end with the line `Nothing else found.` before the `Review scope`, `Reviewed head` and `VERDICT` lines, and the verdict SHALL follow the severity bar: `VERDICT: BLOCK` only when a finding is high or medium, `VERDICT: PASS` with only low findings under `Notes`.

#### Scenario: Round 1 lists everything
- **WHEN** a reviewer is spawned on a diff with no earlier findings
- **THEN** it reports all findings it can raise, including nits, and ends `Nothing else found.` then the three closing lines

#### Scenario: Round 1 with only nits
- **WHEN** round 1 raises only low findings
- **THEN** they are listed under `Notes` and the verdict is `VERDICT: PASS`

#### Scenario: Clean diff
- **WHEN** the checklist raises nothing
- **THEN** the report ends `Nothing else found.`, the three closing lines and `VERDICT: PASS`

### Requirement: Scope-locked later rounds
When the prompt gives earlier findings or a prior verdict file, the reviewer SHALL, with a delta file, check the earlier findings and the delta only, for whether each earlier finding is fixed and whether the fix introduced a regression (the cases below also block), and SHALL give one status line per earlier finding. A new finding outside the delta SHALL count only when it is high (a security issue, data loss, or a crash or wrong result on input the change will meet) or medium because the task's acceptance or a spec requirement is left unmet; other findings SHALL be listed under `Notes`, one line each, and SHALL NOT change the verdict. New code in the delta since the last reviewed head that adds an error path or new behaviour with no test covering it SHALL be medium and block; a nit about it stays under `Notes`. A prompt with a `Prior findings` field, `none` included, SHALL be scope-locked the same way. The final-head full-diff review SHALL always carry `Prior findings`: every finding of every earlier round of the PR, or `none`, and always `Last reviewed head: <full sha>` next to it, whether or not the findings are `none`. That head anchors the untested-new-code rule and is not a delta scope. The prompt SHALL also give `git diff <last reviewed head>..HEAD` as a context file that marks the new code; it is not a delta scope and the verdict still ends `Review scope: full`. With no delta file it reads the whole diff, ends `Review scope: full` and blocks only on an unfixed high or medium prior finding, a regression, a high finding, a medium unmet acceptance or spec requirement, or untested new code in the delta since the last reviewed head. Only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field SHALL be a first review that works the Checklist exhaustively. The severity bar of the `implementer-agent` capability applies unchanged to every scope.

#### Scenario: Later round with a new nit
- **WHEN** a re-review finds all earlier findings fixed and a new style issue in unchanged code
- **THEN** the issue is listed under `Notes` and the verdict is `VERDICT: PASS`

#### Scenario: Later round with a new high finding
- **WHEN** a re-review finds a new crash or wrong result on met input in code the delta did not touch
- **THEN** it blocks with `VERDICT: BLOCK`

#### Scenario: Final-head review with prior findings
- **WHEN** the final-head reviewer is given every earlier round's findings as `Prior findings` and `Last reviewed head`
- **THEN** it reads the full diff, ends `Review scope: full`, and blocks only on an unfixed high or medium prior finding, a regression, a high finding, a medium unmet acceptance or spec requirement, or untested new code in the delta

#### Scenario: Final-head review with findings and a last reviewed head
- **WHEN** the final-head prompt has earlier findings as `Prior findings` and `Last reviewed head: B`, and a commit after B adds a new error path with no test
- **THEN** the prompt also carries `git diff B..HEAD` as a context file, the reviewer treats B as the anchor, finds the untested code in that file, ends `VERDICT: BLOCK` and ends `Review scope: full`, never `delta`

#### Scenario: Final-head review after a clean round 1
- **WHEN** round 1 passed with no findings and the final-head prompt has `Prior findings: none` and the head that passed
- **THEN** the reviewer is scope-locked, not a first review: it ends `Review scope: full` and blocks only on a regression, a high finding, a medium unmet acceptance or spec requirement, or untested new code added since the head that passed

#### Scenario: New error path after a clean round, no test
- **WHEN** round 1 passed clean, a later commit adds a new error path or new behaviour and no test covers it, and the re-review or the final-head review is scope-locked
- **THEN** it is a finding and the verdict is `VERDICT: BLOCK`

#### Scenario: New error path after a clean round, with a test
- **WHEN** the delta adds a new error path and a test that covers it
- **THEN** the lock raises no finding for it

#### Scenario: No Prior findings field
- **WHEN** the prompt has no last reviewed head, no earlier findings and no `Prior findings` field
- **THEN** it is a first review and works the Checklist exhaustively
