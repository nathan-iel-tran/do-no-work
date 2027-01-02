## ADDED Requirements

### Requirement: Full PASS carried over clean base merges
`land.sh check --verdict <file>` and `land.sh chain` SHALL accept one `VERDICT: PASS`, `Review scope: full` verdict whose `Reviewed head:` is A for a PR head H different from A only when H is reachable from A by merge commits, each with exactly two parents, the first on the chain back to A and the second an ancestor of the PR's base branch tip as GitHub reports it now. For each merge it SHALL redo the merge from its two parents in a fresh empty repository filled by fetching from GitHub, with user and system git config and replace refs disabled and the environment cleared, and SHALL require no conflict and a tree identical to the commit's own tree. It SHALL refuse when any `.gitattributes` in either parent or the merge sets a `merge` attribute, when git is older than 2.38, when the PR is tier veto or hold or changes a workflow or local action (tiered on the PR's diff at H), when a saved BLOCK verdict of the PR is not before A, when more than 5 merges are needed, or when any fetch or API read fails. `bin/review-pass` SHALL apply the same check by calling `land.sh chain` and SHALL say in its comment and output that the PASS was for A and carried to H, and SHALL keep the status description in its fixed form. Every other rule SHALL stay. None of the requirements below is in `openspec/specs/`; each is in a change that is not archived, and this requirement SHALL replace or narrow them for one full PASS carried over clean base merges and for nothing else:
- `fix-63-merge-guards` (pr-tooling, "Review pass binds the reviewer and the head"): `review-pass` SHALL replace "exactly `Reviewed head: <sha>`" by also accepting a last `Reviewed head` line that is a full 40-character sha A when `land.sh chain` confirms the carry; a file naming another sha, an abbreviated sha or no sha still posts nothing.
- `feat-69-land-skill` and `feat-183-land-tiers` (land-skill, "Head-bound reviewer verdict", and the `--verdict` wording of "Review evidence, veto timer and hold yes"): `land.sh check` SHALL replace "`Reviewed head:` equals the full head sha" by also accepting head A when the carry is confirmed; a moved head with no confirmed carry still gives `REFUSED`, and veto and hold PRs are never carried.
- `feat-196-review-chain` (land-skill, "Review chain verdict"): "A single verdict file SHALL be judged exactly as before" SHALL be read as: judged as before, or carried when it is for an earlier head and the carry is confirmed; a chain of several links is judged as before.
- `fix-74-review-scope` (pr-tooling, "Review scope on reviewer verdicts"): the merge verdict being a fresh full-diff review of the final head SHALL be narrowed to a full-diff review of the final head or of an earlier head A that is carried; the `Review scope: full` requirement stays.
`feat-190-lander` is not changed: `team-lander` does not call the carry and keeps its exact-head rule.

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
