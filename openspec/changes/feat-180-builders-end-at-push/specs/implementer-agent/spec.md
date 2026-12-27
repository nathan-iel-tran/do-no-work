## ADDED Requirements

### Requirement: Builders end at the push
After the review passes and the implementer has pushed and opened the PR, it SHALL hand back at once with `CI: pending` on that head. It SHALL NOT run `ci-wait`, `gh pr checks --watch`, `sleep` or any other wait for CI, and SHALL NOT poll in the background. The review-before-first-push rules, the review cap and the exemption for a later delta that changes only files under `changelog.d/` are unchanged. A repo that reports no checks SHALL get `CI: none reported`. Where a parent's brief disagrees with the card on review, push, merging main or waiting for CI, the card wins. The card's description SHALL say that it hands back at once after the push with CI pending.

#### Scenario: PR opened
- **WHEN** the implementer has pushed a passed head and opened the PR
- **THEN** it hands back the six lines with `CI: pending` and has run no wait

#### Scenario: Brief asks for a wait
- **WHEN** a brief tells the implementer to wait for CI
- **THEN** the card wins and the implementer hands back with `CI: pending`

### Requirement: Fix run
A brief that names an existing PR, its worktree, its head and the red check names SHALL make the run a fix run. The implementer SHALL read `gh run view <run> -R <owner/repo> --log-failed`, fix the cause, run that suite locally, commit, have the delta reviewed as for any later push with the named head as the last reviewed head, regenerate Proof and update the PR body when the body's facts changed, push once and hand back `CI: pending` again. It SHALL NOT wait for CI.

#### Scenario: Red check named in the brief
- **WHEN** a brief names PR 7, its worktree, its head and the red check `test`
- **THEN** the implementer reads the failed log, fixes the cause, reviews the delta, pushes once and hands back `CI: pending` on the new head
