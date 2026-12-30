## ADDED Requirements

### Requirement: Proof-stamping push
`pr-push [-C DIR] [-R OWNER/REPO] [--pr N] -- CMD...` SHALL run CMD through `pr-proof` in DIR with `--sha` set to the local HEAD and `-count=1` appended to `GOFLAGS`, replace the PR body's `## Proof` heading through its closing `</details>` with the printed block, keep the text after that `</details>` and every other section byte-identical, edit the body with `gh pr edit --body-file`, then push exactly that commit with `git push -u origin <head>:refs/heads/<branch>`. It SHALL exit non-zero before any edit or push when the tree is dirty, the proof run exits non-zero or counts nothing, or the body has no `## Proof` section with a closing `</details>` outside a code fence.

#### Scenario: Body names the pushed head
- **WHEN** a PR body Proof names an older head and `pr-push` succeeds
- **THEN** the body's summary and footer name the local HEAD, the branch on the remote is that HEAD, and the other sections are unchanged

#### Scenario: Refusals
- **WHEN** the tree is dirty, the proof run fails, or the body has no `## Proof` section
- **THEN** it exits non-zero with a message, the body is not edited and nothing is pushed
