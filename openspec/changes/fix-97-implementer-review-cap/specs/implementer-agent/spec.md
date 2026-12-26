## ADDED Requirements

### Requirement: Review cap and fresh PR body
The `implementer` card SHALL cap review at three `VERDICT: BLOCK` verdicts per PR, whatever the findings, counted before and after the push together. After the third it SHALL start no fourth round, SHALL NOT push that head and SHALL hand back early with `Blocked: review cap` and each open finding. The same class of finding in two rounds SHALL be reported in `Blocked` as a wrong approach instead of patched a third time. A delta that changes only prose (docs, a changelog fragment, OpenSpec text, comments) SHALL take no new review round: the implementer pushes it and names it under `Open`. Before each later push, when the Proof counts or anything else the PR body states has changed, the implementer SHALL regenerate Proof with `pr-proof -C <worktree> -- <test command>` on the local head about to be pushed, update the body with `gh pr edit <PR> -R <owner/repo> --body-file <file>`, then push, because CI's review reads the body as it stands when the push event fires.

#### Scenario: Third BLOCK
- **WHEN** a third reviewer verdict on the PR is `VERDICT: BLOCK`, whatever its findings
- **THEN** the implementer starts no fourth round, does not push that head and hands back with `Blocked: review cap` and each open finding

#### Scenario: Same class of finding twice
- **WHEN** two rounds block on the same class of finding
- **THEN** the implementer says in `Blocked` that the approach is wrong instead of patching a third time

#### Scenario: Prose-only delta
- **WHEN** a delta since the last reviewed head changes only docs, a changelog fragment, OpenSpec text or comments
- **THEN** the implementer takes no new round, pushes it and names it under `Open`

#### Scenario: Later push changes the body's facts
- **WHEN** a later push changes the Proof counts or anything else the PR body states
- **THEN** the implementer runs `pr-proof` on the local head, runs `gh pr edit` with `--body-file`, then pushes
