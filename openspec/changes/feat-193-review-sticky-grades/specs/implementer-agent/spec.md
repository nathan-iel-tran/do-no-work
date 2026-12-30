## ADDED Requirements

### Requirement: Declared-untested list and fix scope
Before its first review the implementer SHALL list only the conditional branches, early returns, guards, fallbacks and error paths its diff adds or changes that it declares untested, as `| Branch | File:line | Open: <why> |` rows, or the single line `none` when nothing is untested. It SHALL put the list under `## Proof` and in the reviewer prompt, keep the same rows in the hand-back's `Open`, and keep them whenever Proof is regenerated. An untested branch a reviewer finds that is not in the list SHALL be a sweep failure: it Greps the repo for the pattern and redoes the whole list, not one row. From round 2 on it SHALL fix only the findings, with no new harness, checker, test framework or extras beyond what a finding needs. It SHALL save a reviewer's report to a verdict file byte-for-byte, with no shortened paths, reformatting or trimming; a report too long or holding something unsafe is said so in the hand-back and not edited.

#### Scenario: Nothing untested
- **WHEN** every branch the diff adds has a test
- **THEN** the list is the single line `none`

#### Scenario: Branch missing from the list
- **WHEN** a reviewer finds an untested branch the list did not name
- **THEN** the implementer Greps the repo for the pattern and redoes the whole list

#### Scenario: Round 2 fix
- **WHEN** round 1 BLOCKed with one finding
- **THEN** the fix touches only what that finding needs

#### Scenario: Verdict file
- **WHEN** the implementer saves a reviewer's report
- **THEN** the file is the report byte-for-byte

## MODIFIED Requirements

### Requirement: Self-review against the reviewer checklist
Before its first push, and before it asks for round 1, the implementer SHALL read the `reviewer` card's `## Checklist` and run it on its own diff, fixing each item it raises. When a reviewer names a finding class, it SHALL fix every instance of that class the finding lists, across the diff and, where the reviewer's repo-wide sweep lists instances outside it (parallel lists, docs, diagrams), there too, not only the cited line. Items a reviewer lists under `Notes` SHALL go under `Open` in the hand-back. The review cap and the delta-review rule are unchanged.

#### Scenario: Checklist before round 1
- **WHEN** the implementer has committed its change and has not yet spawned a reviewer
- **THEN** it has run the reviewer checklist on its diff and fixed what it raised

#### Scenario: Named finding class
- **WHEN** a reviewer finds an unquoted path in one call site
- **THEN** the implementer fixes every call site of that class the finding lists, in the diff and outside it, before the next round

### Requirement: Prior findings file in the hand-back
The implementer SHALL keep every reviewer finding and every reviewer Note of every round verbatim, then its declared Open list (rows or `none`), in one file in its `mktemp -d` directory and name it in the hand-back with one line, `Prior findings: <absolute path, or none>`, with `none` only when no round raised a finding or a Note and the declared Open list is `none` (never a path to an empty file). The `land` and `autobuild` skills SHALL tell the parent to pass that file's content as `Prior findings` to the final-head reviewer, or `none`, and always `Last reviewed head: <full sha>` next to it, taken from the SHA on the hand-back's `Review` line, whether or not the findings are `none`, and the `<last reviewed head>..HEAD` diff in a file as context, which marks the new code and is not a delta scope.

#### Scenario: Findings in two rounds
- **WHEN** rounds 1 and 2 each ended `VERDICT: BLOCK` with findings
- **THEN** the file holds both rounds' findings verbatim and the hand-back's `Prior findings` line is its absolute path

#### Scenario: Only Notes
- **WHEN** round 1 passed with only Notes
- **THEN** the file holds the Notes and the Open list, and the hand-back's `Prior findings` line is its path, not `none`

#### Scenario: Last reviewed head with findings
- **WHEN** round 1 BLOCKed, the delta passed at head B and the hand-back's `Review` line names B
- **THEN** the parent gives the final-head reviewer the findings and `Last reviewed head: B`, so the head is present although `Prior findings` is not `none`

#### Scenario: Clean first review
- **WHEN** round 1 passed with no findings or Notes and the declared Open list is `none`
- **THEN** the hand-back's `Prior findings` line is `none`
