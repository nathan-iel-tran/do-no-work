## ADDED Requirements

### Requirement: Full PASS carried over clean base merges
`land.sh check --verdict <file>` and `land.sh chain` SHALL accept one `VERDICT: PASS`, `Review scope: full` verdict whose `Reviewed head:` is A for a PR head H different from A only when H is reachable from A by merge commits, each with exactly two parents, the first on the chain back to A and the second an ancestor of the PR's base branch tip as GitHub reports it now. For each merge it SHALL redo the merge from its two parents in a fresh empty repository filled by fetching from GitHub, with user and system git config and replace refs disabled and the environment cleared, and SHALL require no conflict and a tree identical to the commit's own tree. It SHALL refuse when any `.gitattributes` in either parent or the merge sets a `merge` attribute, when git is older than 2.38, when the PR is tier veto or hold or changes a workflow or local action (tiered on the PR's diff at H), when a saved BLOCK verdict of the PR is not before A, when more than 5 merges are needed, or when any fetch or API read fails. `bin/review-pass` SHALL apply the same check by calling `land.sh chain` and SHALL say in its comment and output that the PASS was for A and carried to H, and SHALL keep the status description in its fixed form. Every other rule SHALL stay.

#### Scenario: Clean merges
- **WHEN** H is A plus one or two clean merges of the base branch
- **THEN** `land.sh check` accepts the verdict and prints that the PASS was for A and carried to H

#### Scenario: Edit hidden in the merge
- **WHEN** a merge commit's tree differs from the redone merge, or it resolved a conflict by hand
- **THEN** the verdict is refused as for another head

#### Scenario: Other history
- **WHEN** H has a plain commit, an octopus merge or a merge of a branch that is not on the base after A
- **THEN** the verdict is refused as for another head

#### Scenario: Guarded PRs
- **WHEN** the PR is tier veto or hold or changes a workflow, or a BLOCK of the PR is after A
- **THEN** the verdict is refused as for another head
