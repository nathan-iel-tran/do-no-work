## ADDED Requirements

### Requirement: Self-review against the reviewer checklist
Before its first push, and before it asks for round 1, the implementer SHALL read the `reviewer` card's `## Checklist` and run it on its own diff, fixing each item it raises. When a reviewer names a finding class, it SHALL fix every instance of that class across the diff, not only the cited line. Items a reviewer lists under `Notes` SHALL go under `Open` in the hand-back. The review cap and the delta-review rule are unchanged.

#### Scenario: Checklist before round 1
- **WHEN** the implementer has committed its change and has not yet spawned a reviewer
- **THEN** it has run the reviewer checklist on its diff and fixed what it raised

#### Scenario: Named finding class
- **WHEN** a reviewer finds an unquoted path in one call site
- **THEN** the implementer fixes every call site of that class in the diff before the next round

### Requirement: Prior findings file in the hand-back
The implementer SHALL keep every reviewer finding of every round verbatim in one file in its `mktemp -d` directory and name it in the hand-back with one added line, `Prior findings: <absolute path, or none>`, with `none` whenever no round raised a finding (never a path to an empty file). The `land` and `autobuild` skills SHALL tell the parent to pass that file's content as `Prior findings` to the final-head reviewer, or `none`, and always `Last reviewed head: <full sha>` next to it, taken from the SHA on the hand-back's `Review` line, whether or not the findings are `none`, and the `<last reviewed head>..HEAD` diff in a file as context, which marks the new code and is not a delta scope. This line SHALL replace the earlier "six lines" count of the hand-back: the report is the six lines of the earlier requirements plus this seventh.

#### Scenario: Findings in two rounds
- **WHEN** rounds 1 and 2 each ended `VERDICT: BLOCK` with findings
- **THEN** the file holds both rounds' findings verbatim and the hand-back's `Prior findings` line is its absolute path

#### Scenario: Last reviewed head with findings
- **WHEN** round 1 BLOCKed, the delta passed at head B and the hand-back's `Review` line names B
- **THEN** the parent gives the final-head reviewer the findings and `Last reviewed head: B`, so the head is present although `Prior findings` is not `none`

#### Scenario: Clean first review
- **WHEN** round 1 passed with no findings
- **THEN** the hand-back's `Prior findings` line is `none`

## MODIFIED Requirements

### Requirement: Fresh reviewer per round, delta only
The implementer SHALL NOT resume a reviewer with `SendMessage`: the reply of a resumed reviewer reaches a nested agent only while that agent keeps making tool calls, there is no blocking call to wait with, and a reply that arrives after the agent ends its turn is delivered to the main session. Each round after the first SHALL be a fresh foreground reviewer whose prompt carries the last reviewed head, the delta diff file (`<last reviewed head>..HEAD`), the full diff file for context and every earlier finding word for word, each marked fixed (with the commit) or disputed (with `file:line` evidence). A re-review SHALL cover only the earlier findings and the delta.

`claude/agents/reviewer.md` SHALL have a `## Re-review` section. When the prompt names the last reviewed head, lists earlier findings, gives a prior verdict file or has a `Prior findings` field (`none` included), the scope SHALL be locked: the reviewer SHALL check the earlier findings the prompt lists and the delta only, and only for whether each earlier finding is fixed and whether the fix introduced a regression. A new finding outside the delta SHALL count only when it is high (a security issue, data loss, or a crash or wrong result on input the change will meet) or medium because the task's acceptance or a spec requirement is left unmet. A break the delta causes elsewhere, such as an unchanged caller of a changed signature, SHALL count as part of the delta, and so SHALL new code in the delta that adds an error path or new behaviour with no test covering it, which blocks as medium. Other findings outside the delta SHALL be listed under `Notes`, one line each, and SHALL NOT change the verdict. Every review SHALL tag each finding high, medium or low and end `VERDICT: BLOCK` only when a finding is high or medium; low findings go under `Notes` and with only Notes the verdict is `VERDICT: PASS`. The first review of a diff SHALL stay a full review under the same bar.

#### Scenario: Re-review after a fix
- **WHEN** the implementer spawns the next round's reviewer with the earlier findings and the delta since the head the last round read
- **THEN** the reviewer checks those findings and the delta, and ends `VERDICT: PASS` or `VERDICT: BLOCK`

#### Scenario: New low finding outside the delta
- **WHEN** a re-review notices a low-severity issue in code outside the delta
- **THEN** it is listed under `Notes`, the verdict ignores it, and the implementer reports it under `Open`

#### Scenario: New high finding outside the delta
- **WHEN** a re-review notices a high-severity (or medium acceptance or spec) issue in code outside the delta
- **THEN** it is a finding and the verdict is `VERDICT: BLOCK`

#### Scenario: New error path after a clean round, no test
- **WHEN** round 1 passed clean and a later delta adds a new error path with no test covering it
- **THEN** the re-review is a finding and the verdict is `VERDICT: BLOCK`, so the implementer fixes it with a test and does not list it under `Open`

#### Scenario: Delta breaks unchanged code
- **WHEN** the delta changes a signature and an unchanged caller breaks
- **THEN** the break is part of the delta and is a finding

#### Scenario: Round 1 passed, CI went red
- **WHEN** the first review passed with no findings and a later fix needs review
- **THEN** the prompt names the last reviewed head and the reviewer treats it as a re-review of the delta
