## ADDED Requirements

### Requirement: Exhaustive full review
A `reviewer` full review with no earlier findings SHALL work through the card's single `## Checklist` and report every finding in one pass, nits included, each with `file:line`, what is wrong and a failure scenario (for a Checklist item with no runtime failure, such as a narration comment, the Checklist line it breaks). The checklist SHALL cover at least: every new branch or error path has a test that fails without it; spec deltas name any older requirement they replace or contradict; docs, the changelog fragment, README and TODO match the code; edge inputs (empty, non-ASCII or quoted paths, NaN or negative numbers, non-numeric environment values) are handled or rejected; the same bug class is checked at every call site, not only the one shown; no swallowed errors; no narration comments. The report SHALL end with the line `Nothing else found.` before the `Review scope`, `Reviewed head` and `VERDICT` lines, and any finding SHALL make the verdict `VERDICT: BLOCK`.

#### Scenario: Round 1 lists everything
- **WHEN** a reviewer is spawned on a diff with no earlier findings
- **THEN** it reports all findings it can raise, including nits, and ends `Nothing else found.` then the three closing lines

#### Scenario: Clean diff
- **WHEN** the checklist raises nothing
- **THEN** the report ends `Nothing else found.`, the three closing lines and `VERDICT: PASS`

### Requirement: Scope-locked later rounds
When the prompt gives earlier findings or a prior verdict file, the reviewer SHALL check only that each earlier finding is fixed and that the fix introduced no regression, and SHALL give one status line per earlier finding. A new finding that is not a real bug (wrong behaviour, security, data loss, or an unmet acceptance or spec requirement) SHALL be listed under `Follow-ups (non-blocking)`, one line each, and SHALL NOT change the verdict. A real bug blocks wherever it is. The final-head full-diff review SHALL keep the same lock against round 1's findings, given as `Prior findings` with no last reviewed head and no delta, and still ends `Review scope: full`. This replaces the earlier rule that a finding outside the delta counts only when it is high, and the earlier `Notes` list.

#### Scenario: Later round with a new nit
- **WHEN** a re-review finds all earlier findings fixed and a new style issue in unchanged code
- **THEN** the issue is listed under `Follow-ups (non-blocking)` and the verdict is `VERDICT: PASS`

#### Scenario: Later round with a new real bug
- **WHEN** a re-review finds a new wrong behaviour in code the delta did not touch
- **THEN** it blocks with `VERDICT: BLOCK`

#### Scenario: Final-head review with prior findings
- **WHEN** the final-head reviewer is given round 1's findings as `Prior findings`
- **THEN** it reads the full diff, ends `Review scope: full`, and blocks only on an unfixed prior finding, a regression or a real bug
