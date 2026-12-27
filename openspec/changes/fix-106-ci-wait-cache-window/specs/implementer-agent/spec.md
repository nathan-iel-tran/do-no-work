## MODIFIED Requirements

### Requirement: Foreground CI wait and one hand-back
After pushing, the implementer SHALL open the PR with the repo's template sections (`## What`, `## Why`, `## Proof`, `## Risk + rollback`, `## Checklist`) followed by a last `## Lessons` section of one or two bullets on what surprised it, or `- none`, so the librarian has something to curate. It SHALL write the PR body file outside the worktree. It SHALL wait for CI in the foreground with the repo's wait tool at `CI_WAIT_TIMEOUT=270` under the Bash tool's 5-minute timeout (300000), so each wait returns inside the 5 minutes a subagent's prompt cache lives, calling it again until every required check has settled; `ci-wait` exiting 1 for `timed out` or for `no checks reported` SHALL be told apart from a red check by its output. It SHALL NOT wait in the background or poll with `sleep` or a monitor. On a red check it SHALL read the failing log, fix the cause, review the delta and push once per round. Before each later push, when the Proof counts or anything else the PR body states has changed, it SHALL regenerate Proof with `pr-proof -C <worktree> -- <test command>` on the local head about to be pushed, update the body with `gh pr edit <PR> -R <owner/repo> --body-file <file>`, then push, because CI's review reads the body as it stands when the push event fires.

The implementer SHALL hand back once, when every required check is green on the head the reviewer passed, or on a later head that changes only files under `changelog.d/` and is named under `Open`, with exactly these lines: `PR`, `Head` (full SHA), `CI` (state on that head), `Review` (verdict on the head the reviewer passed, which may precede an exempt `changelog.d/` head named under `Open`, rounds, the last round's reviewer agent ID; one line per lane, each with at most one parenthetical), `Tests` (one summary line) and `Open` (leftovers only, one line each, or none). A round is one reviewer verdict, the first included. It SHALL hand back early only when blocked on the owner, when a hard rule would be broken, when three rounds have failed on one check or one finding (three BLOCKs on the same finding, or three red runs of one check), or at the review cap; an early hand-back SHALL use the same lines, add a `Blocked` line and report each line as it stands. `needs review` is neither the hand-back nor an early one: it is a hand-back before any push, with no CI to report. A repo that reports no checks SHALL get `CI: none reported` and no further waiting. No line of the report SHALL be a bare `VERDICT:` line.

#### Scenario: Wait inside the cache window
- **WHEN** the implementer waits for CI after a push
- **THEN** it runs `CI_WAIT_TIMEOUT=270 ci-wait` with a Bash timeout of 300000 and calls it again on `timed out`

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
