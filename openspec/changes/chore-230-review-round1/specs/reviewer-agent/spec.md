## ADDED Requirements

### Requirement: Exhaustive full review
A `reviewer` first review (no last reviewed head, no earlier findings and no `Prior findings` field) SHALL work through the card's single `## Checklist` and report every finding in one pass, nits included, each with `file:line`, what is wrong and a failure scenario (for a Checklist item with no runtime failure, such as a narration comment, the Checklist line it breaks). The checklist SHALL cover at least: every new branch or error path has a test that fails without it; spec deltas name any older requirement they replace or contradict; docs, the changelog fragment, README and TODO match the code; edge inputs (empty, non-ASCII or quoted paths, NaN or negative numbers, non-numeric environment values) are handled or rejected; the same bug class is checked at every call site, not only the one shown; no swallowed errors; no narration comments. The report SHALL end with the line `Nothing else found.` before the `Review scope`, `Reviewed head` and `VERDICT` lines, and any finding SHALL make the verdict `VERDICT: BLOCK`.

#### Scenario: Round 1 lists everything
- **WHEN** a reviewer is spawned on a diff with no earlier findings
- **THEN** it reports all findings it can raise, including nits, and ends `Nothing else found.` then the three closing lines

#### Scenario: Clean diff
- **WHEN** the checklist raises nothing
- **THEN** the report ends `Nothing else found.`, the three closing lines and `VERDICT: PASS`

### Requirement: Scope-locked later rounds
When the prompt gives earlier findings or a prior verdict file, the reviewer SHALL check only that each earlier finding is fixed and that the fix introduced no regression, and SHALL give one status line per earlier finding. A new finding that is not a real bug (wrong behaviour, security, data loss, or an unmet acceptance or spec requirement) SHALL be listed under `Follow-ups (non-blocking)`, one line each, and SHALL NOT change the verdict. A real bug blocks wherever it is. New code in the delta since the last reviewed head that adds a new error path or new behaviour with no test covering it SHALL block the same as a real bug; a non-bug nit about it stays under `Follow-ups (non-blocking)`. A prompt with a `Prior findings` field, `none` included, SHALL be scope-locked the same way. The final-head full-diff review SHALL always carry `Prior findings`: every finding of every earlier round of the PR, or `none` with the head that earlier passed. With no last reviewed head and no delta it reads the whole diff, ends `Review scope: full` and blocks only on an unfixed prior finding, a regression, a real bug or untested new code in the delta since the last reviewed head. Only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field SHALL be a first review that works the Checklist exhaustively. This replaces the earlier rule that a finding outside the delta counts only when it is high, and the earlier `Notes` list.

#### Scenario: Later round with a new nit
- **WHEN** a re-review finds all earlier findings fixed and a new style issue in unchanged code
- **THEN** the issue is listed under `Follow-ups (non-blocking)` and the verdict is `VERDICT: PASS`

#### Scenario: Later round with a new real bug
- **WHEN** a re-review finds a new wrong behaviour in code the delta did not touch
- **THEN** it blocks with `VERDICT: BLOCK`

#### Scenario: Final-head review with prior findings
- **WHEN** the final-head reviewer is given every earlier round's findings as `Prior findings`
- **THEN** it reads the full diff, ends `Review scope: full`, and blocks only on an unfixed prior finding, a regression, a real bug or untested new code in the delta

#### Scenario: Final-head review after a clean round 1
- **WHEN** round 1 passed with no findings and the final-head prompt has `Prior findings: none` and the head that passed
- **THEN** the reviewer is scope-locked, not a first review: it ends `Review scope: full` and blocks only on a regression, a real bug or untested new code added since the head that passed

#### Scenario: New error path after a clean round, no test
- **WHEN** round 1 passed clean, a later commit adds a new error path or new behaviour and no test covers it, and the re-review or the final-head review is scope-locked
- **THEN** it is a finding and the verdict is `VERDICT: BLOCK`

#### Scenario: New error path after a clean round, with a test
- **WHEN** the delta adds a new error path and a test that covers it
- **THEN** the lock raises no finding for it

#### Scenario: No Prior findings field
- **WHEN** the prompt has no last reviewed head, no earlier findings and no `Prior findings` field
- **THEN** it is a first review and works the Checklist exhaustively
