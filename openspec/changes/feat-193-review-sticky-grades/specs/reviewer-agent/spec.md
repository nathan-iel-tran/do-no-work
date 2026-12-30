## ADDED Requirements

### Requirement: Sticky grades
Every later review of a PR SHALL get all earlier verdicts' findings and Notes and the PR's declared Open list. A finding SHALL keep the grade an earlier review gave it while the code under it is unchanged: the reviewer SHALL NOT raise a low item again or move any item to a higher grade unless the code under it changed since that grade. The declared Open list SHALL be context only and never excuse new or changed code with no test. A finding on code an earlier full review read SHALL say why that review missed it and SHALL be at most medium unless it is a real defect (wrong behaviour or a security issue), not a missing test. A final-head review SHALL stay full scope and take these grades as read-only inputs. A BLOCK report SHALL hold findings only; optional suggestions go under `Notes`. When a finding names a class, the reviewer SHALL Grep the repo for the changed literal or pattern, parallel lists, docs and diagrams outside the diff included, and list every other instance with `file:line` in that one finding.

#### Scenario: Earlier low, code unchanged
- **WHEN** round 1 graded an item low and the code under it is unchanged
- **THEN** a later review does not raise it again and does not grade it medium

#### Scenario: Earlier medium, code unchanged
- **WHEN** an earlier review graded a finding medium and the code under it is unchanged
- **THEN** a later review keeps it medium, not high

#### Scenario: Open list and new code
- **WHEN** the declared Open list names a branch and a later delta adds new code with no test
- **THEN** the new code is still a finding

#### Scenario: Class outside the diff
- **WHEN** a reviewer finds a stale literal in the diff
- **THEN** one finding lists every other instance in the repo, docs included

## MODIFIED Requirements

### Requirement: Scope-locked later rounds
When the prompt gives earlier findings or a prior verdict file, the reviewer SHALL, with a delta file, check the earlier findings and the delta only, for whether each earlier finding is fixed and whether the fix introduced a regression (the cases below also block), and SHALL give one status line per earlier finding. A new finding outside the delta SHALL count only when it is high (a security issue, data loss, or a crash or wrong result on input the change will meet) or medium because the task's acceptance or a spec requirement is left unmet, and SHALL follow the sticky-grade rules; other findings SHALL be listed under `Notes`, one line each, and SHALL NOT change the verdict. New code in the delta since the last reviewed head that adds an error path or new behaviour with no test covering it SHALL be medium and block; a nit about it stays under `Notes`. A prompt with a `Prior findings` field, `none` included, SHALL be scope-locked the same way. The final-head full-diff review SHALL always carry `Prior findings`: every finding and Note of every earlier round of the PR and the declared Open list, or `none`, and always `Last reviewed head: <full sha>` next to it, whether or not the findings are `none`. That head anchors the untested-new-code rule and is not a delta scope. The prompt SHALL also give `git diff <last reviewed head>..HEAD` as a context file that marks the new code; it is not a delta scope and the verdict still ends `Review scope: full`. With no delta file it reads the whole diff, ends `Review scope: full` and blocks only on an unfixed high or medium prior finding, a regression, a high finding, a medium unmet acceptance or spec requirement, or untested new code in the delta since the last reviewed head. Only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field SHALL be a first review that works the Checklist exhaustively. The severity bar of the `implementer-agent` capability applies unchanged to every scope.

#### Scenario: Later round with a new nit
- **WHEN** a re-review finds all earlier findings fixed and a new style issue in unchanged code
- **THEN** the issue is listed under `Notes` and the verdict is `VERDICT: PASS`

#### Scenario: Later round with a new high finding
- **WHEN** a re-review finds a new crash or wrong result on met input in code the delta did not touch
- **THEN** it blocks with `VERDICT: BLOCK`

#### Scenario: Late finding on code already read
- **WHEN** a final-head review finds a missing-test gap in code an earlier full review read
- **THEN** it says why the earlier review missed it and grades it at most medium, and with no real defect that medium is the only grade it may take

#### Scenario: Final-head review with prior findings
- **WHEN** the final-head reviewer is given every earlier round's findings, Notes and the Open list as `Prior findings` and `Last reviewed head`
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
