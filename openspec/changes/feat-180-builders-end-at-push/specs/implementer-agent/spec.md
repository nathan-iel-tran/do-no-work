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
A brief that names an existing PR, its worktree, its head, the red check names and the PR's BLOCK count so far SHALL make the run a fix run. The implementer SHALL count review `VERDICT: BLOCK` verdicts from that number toward the cap of three per PR, and at 3 already SHALL start no round, push nothing and hand back `Blocked: review cap`. A fix-run brief without the BLOCK count SHALL get `Blocked: brief lacks the BLOCK count` and no work. A red check SHALL NOT be a reason to hand back early, since the parent limits fix runs; the early hand-back conditions are the owner, a hard rule, three BLOCKs on one finding and the review cap. The implementer SHALL read `gh run view <run> -R <owner/repo> --log-failed`, fix the cause, run that suite locally, commit, have the delta reviewed as for any later push with the named head as the last reviewed head, regenerate Proof and update the PR body when the body's facts changed, push once and hand back `CI: pending` again. It SHALL NOT wait for CI.

#### Scenario: Red check named in the brief
- **WHEN** a brief names PR 7, its worktree, its head, the red check `test` and 1 BLOCK so far
- **THEN** the implementer reads the failed log, fixes the cause, reviews the delta, pushes once and hands back `CI: pending` on the new head

#### Scenario: Cap already reached
- **WHEN** a fix-run brief says the PR has 3 BLOCKs so far
- **THEN** the implementer starts no review round, pushes nothing and hands back `Blocked: review cap`

#### Scenario: Count missing
- **WHEN** a brief names a PR and red checks but no BLOCK count
- **THEN** the implementer hands back `Blocked: brief lacks the BLOCK count`
