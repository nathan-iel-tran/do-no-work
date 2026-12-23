## ADDED Requirements

### Requirement: Head-bound independent review status
`review-pass <owner/repo> <pr> <sha> <verdict-file>` SHALL read the last line of the verdict file that starts with `VERDICT` (after optional leading blanks) and exit 1 without posting unless that line is exactly `VERDICT: PASS`. It SHALL exit 1 without posting unless `<sha>` equals the PR's current head sha. On success it SHALL post the verdict file as a PR comment and a commit status on `<sha>` with context `independent-review`, state `success` and a short description. It SHALL never post a state other than `success`. Bad usage or a failed `gh` call SHALL exit 2.

#### Scenario: PASS on the current head
- **WHEN** the verdict file ends with the line `VERDICT: PASS` and `<sha>` is the PR head
- **THEN** a PR comment with the file and a `success` `independent-review` status on `<sha>` are posted and the exit code is 0

#### Scenario: BLOCK
- **WHEN** the last verdict line is `VERDICT: BLOCK`
- **THEN** nothing is posted and the exit code is 1

#### Scenario: Inexact form
- **WHEN** the last verdict line is `VERDICT PASS`, `VERDICT:PASS`, `verdict: PASS` or `VERDICT: PASS maybe`
- **THEN** nothing is posted and the exit code is 1

#### Scenario: Stale sha
- **WHEN** `<sha>` is not the PR's current head
- **THEN** nothing is posted and the exit code is 1

#### Scenario: Earlier PASS, later BLOCK
- **WHEN** the file holds `VERDICT: PASS` and later `VERDICT: BLOCK`
- **THEN** nothing is posted
