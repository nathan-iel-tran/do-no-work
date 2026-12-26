## MODIFIED Requirements

### Requirement: Independent review before the first push
The implementer SHALL NOT run `git push` until an independent `reviewer` agent has passed its local head. A pass is a final line that begins `VERDICT: PASS`, so a later `PASS+NOTES` counts, and whatever the reviewer lists as notes goes under `Open` in the hand-back. It SHALL keep one record per review lane (the lens, if any, the earlier findings and the head last reviewed); one lane without a lens is the default, and a round passes when every lane passes. It SHALL spawn the reviewer with the Agent tool in the foreground (`subagent_type: reviewer`, `run_in_background: false`), giving the worktree path, the base and head SHAs, a diff file written by `git diff --output=<file>` into a new temporary directory outside the worktree, the change id or the brief's acceptance, and the repo rules to check, and SHALL NOT pass its own conclusion that the code is right. On BLOCK it SHALL fix each finding at its cause and review again before pushing. Three `VERDICT: BLOCK` verdicts on one PR, whatever the findings, counted before and after the push together, are the review cap: after the third it SHALL start no fourth round, SHALL NOT push that head and SHALL hand back early with `Blocked: review cap` and each open finding; with no Agent tool it counts the parent's BLOCK findings the same way and hands back `needs review` with `Blocked: review cap` instead of pushing. The same class of finding in two rounds SHALL be reported in `Blocked` as a wrong approach instead of patched a third time. Every head it pushes later SHALL carry a pass on that head: it reviews the delta first, then pushes, except a delta after a pass that changes only files under `changelog.d/` or `docs/`, which takes no new round: the implementer pushes it and names it under `Open`. Agent cards, skills, hooks, scripts, tests and OpenSpec text are behaviour and are never exempt. A merge of `origin/main` SHALL be reviewed as a delta of its own, written to a file with `git show --remerge-diff --format= --output=<file> <merge>` (git 2.36 or newer; `--format=` drops the commit header, so the file is empty for a clean merge), with main's own changes out of scope; an empty file is a clean merge with nothing to review.

#### Scenario: First push
- **WHEN** the implementer finishes its tests and lint
- **THEN** it spawns one reviewer on the local diff and pushes only after that reviewer's `VERDICT: PASS`

#### Scenario: Reviewer blocks
- **WHEN** the reviewer ends `VERDICT: BLOCK`
- **THEN** the implementer fixes each finding, commits, spawns a fresh reviewer on the delta with the earlier findings, and pushes nothing until a pass

#### Scenario: Third BLOCK
- **WHEN** a third reviewer verdict on the PR is `VERDICT: BLOCK`, whatever its findings
- **THEN** the implementer starts no fourth round, does not push that head and hands back with `Blocked: review cap` and each open finding

#### Scenario: Same class of finding twice
- **WHEN** two rounds block on the same class of finding
- **THEN** the implementer says in `Blocked` that the approach is wrong instead of patching a third time

#### Scenario: Docs-only delta
- **WHEN** a delta after a reviewer PASS changes only files under `changelog.d/` or `docs/`
- **THEN** the implementer takes no new round, pushes it and names it under `Open`

#### Scenario: Cap on the needs review path
- **WHEN** the parent's third `VERDICT: BLOCK` findings reach an implementer with no Agent tool
- **THEN** it hands back `needs review` with `Blocked: review cap` and each open finding, and does not push

#### Scenario: Hand-back on an exempt head
- **WHEN** the reviewer passed head P and a later push D changes only files under `changelog.d/` or `docs/`
- **THEN** the hand-back reads `Head: D`, `Review: PASS on P` and names D under `Open`

#### Scenario: Agent card or spec delta
- **WHEN** a delta after a reviewer PASS changes an agent card or an OpenSpec spec
- **THEN** the implementer reviews the delta before pushing

### Requirement: Foreground CI wait and one hand-back
After pushing, the implementer SHALL open the PR with the repo's template sections (`## What`, `## Why`, `## Proof`, `## Risk + rollback`, `## Checklist`) followed by a last `## Lessons` section of one or two bullets on what surprised it, or `- none`, so the librarian has something to curate. It SHALL write the PR body file outside the worktree. It SHALL wait for CI in the foreground with the repo's wait tool under the Bash tool's 10-minute timeout (600000), calling it again until every required check has settled; `ci-wait` exiting 1 for `timed out` or for `no checks reported` SHALL be told apart from a red check by its output. It SHALL NOT wait in the background or poll with `sleep` or a monitor. On a red check it SHALL read the failing log, fix the cause, review the delta and push once per round. Before each later push, when the Proof counts or anything else the PR body states has changed, it SHALL regenerate Proof with `pr-proof -C <worktree> -- <test command>` on the local head about to be pushed, update the body with `gh pr edit <PR> -R <owner/repo> --body-file <file>`, then push, because CI's review reads the body as it stands when the push event fires.

The implementer SHALL hand back once, when every required check is green on the head the reviewer passed, or on a later head that changes only files under `changelog.d/` or `docs/` and is named under `Open`, with exactly these lines: `PR`, `Head` (full SHA), `CI` (state on that head), `Review` (verdict on the head the reviewer passed, which may precede an exempt `changelog.d/` or `docs/` head named under `Open`, rounds, the last round's reviewer agent ID; one line per lane, each with at most one parenthetical), `Tests` (one summary line) and `Open` (leftovers only, one line each, or none). A round is one reviewer verdict, the first included. It SHALL hand back early only when blocked on the owner, when a hard rule would be broken, when three rounds have failed on one check or one finding (three BLOCKs on the same finding, or three red runs of one check), or at the review cap; an early hand-back SHALL use the same lines, add a `Blocked` line and report each line as it stands. `needs review` is neither the hand-back nor an early one: it is a hand-back before any push, with no CI to report. A repo that reports no checks SHALL get `CI: none reported` and no further waiting. No line of the report SHALL be a bare `VERDICT:` line.

#### Scenario: Red check
- **WHEN** a required check fails on the pushed head
- **THEN** the implementer fixes the cause, has a reviewer pass the delta, pushes once and waits again, without handing back

#### Scenario: Final hand-back
- **WHEN** every required check is green on the head the reviewer passed
- **THEN** the report is the six lines, with the PR link, the full head SHA, the CI state, the review verdict on that SHA, one test summary line and the open items

#### Scenario: Three rounds on one check
- **WHEN** three rounds have failed on the same check or finding
- **THEN** the implementer hands back early with the same lines and a `Blocked` line

#### Scenario: Later push changes the body's facts
- **WHEN** a later push changes the Proof counts or anything else the PR body states
- **THEN** the implementer runs `pr-proof` on the local head, runs `gh pr edit` with `--body-file`, then pushes
