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
The implementer SHALL keep every reviewer finding of every round verbatim in one file in its `mktemp -d` directory and name it in the hand-back with one added line, `Prior findings: <absolute path, or none>`, with `none` whenever no round raised a finding (never a path to an empty file). The `land` and `autobuild` skills SHALL tell the parent to pass that file's content as `Prior findings` to the final-head reviewer, or `none`, and always `Last reviewed head: <full sha>` next to it, taken from the SHA on the hand-back's `Review` line, whether or not the findings are `none`, and the `<last reviewed head>..HEAD` diff in a file as context, which marks the new code and is not a delta scope.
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

### Requirement: Foreground CI wait and one hand-back
After pushing, the implementer SHALL open the PR with the repo's template sections (`## What`, `## Why`, `## Proof`, `## Risk + rollback`, `## Checklist`) followed by a last `## Lessons` section of one or two bullets on what surprised it, or `- none`, so the librarian has something to curate. It SHALL write the PR body file outside the worktree. It SHALL wait for CI in the foreground with the repo's wait tool at `CI_WAIT_TIMEOUT=270` under the Bash tool's 5-minute timeout (300000), so each wait returns inside the 5 minutes a subagent's prompt cache lives, calling it again until every required check has settled; `ci-wait` exiting 1 for `timed out` or for `no checks reported` SHALL be told apart from a red check by its output. It SHALL NOT wait in the background or poll with `sleep` or a monitor. On a red check it SHALL read the failing log, fix the cause, review the delta and push once per round. Before each later push, when the Proof counts or anything else the PR body states has changed, it SHALL regenerate Proof with `pr-proof -C <worktree> -- <test command>` on the local head about to be pushed, update the body with `gh pr edit <PR> -R <owner/repo> --body-file <file>`, then push, because CI's review reads the body as it stands when the push event fires.

The implementer SHALL hand back once, when every required check is green on the head the reviewer passed, or on a later head that changes only files under `changelog.d/` and is named under `Open`, with exactly these lines: `PR`, `Head` (full SHA), `CI` (state on that head), `Review` (verdict on the head the reviewer passed, which may precede an exempt `changelog.d/` head named under `Open`, rounds, the last round's reviewer agent ID; one line per lane, each with at most one parenthetical), `Tests` (one summary line), `Open` (leftovers only, one line each, or none) and `Prior findings` (the absolute path of the file holding every reviewer finding of every round, or `none`). A round is one reviewer verdict, the first included. It SHALL hand back early only when blocked on the owner, when a hard rule would be broken, when three rounds have failed on one check or one finding (three BLOCKs on the same finding, or three red runs of one check), or at the review cap; an early hand-back SHALL use the same lines, add a `Blocked` line and report each line as it stands. `needs review` is neither the hand-back nor an early one: it is a hand-back before any push, with no CI to report. A repo that reports no checks SHALL get `CI: none reported` and no further waiting. No line of the report SHALL be a bare `VERDICT:` line.

#### Scenario: Wait inside the cache window
- **WHEN** the implementer waits for CI after a push
- **THEN** it runs `CI_WAIT_TIMEOUT=270 ci-wait` with a Bash timeout of 300000 and calls it again on `timed out`

#### Scenario: Red check
- **WHEN** a required check fails on the pushed head
- **THEN** the implementer fixes the cause, has a reviewer pass the delta, pushes once and waits again, without handing back

#### Scenario: Final hand-back
- **WHEN** every required check is green on the head the reviewer passed
- **THEN** the report is the seven lines, with the PR link, the full head SHA, the CI state, the review verdict on that SHA, one test summary line, the open items and the `Prior findings` path or `none`

#### Scenario: Three rounds on one check
- **WHEN** three rounds have failed on the same check or finding
- **THEN** the implementer hands back early with the same seven lines and a `Blocked` line

#### Scenario: Later push changes the body's facts
- **WHEN** a later push changes the Proof counts or anything else the PR body states
- **THEN** the implementer runs `pr-proof` on the local head, runs `gh pr edit` with `--body-file`, then pushes
