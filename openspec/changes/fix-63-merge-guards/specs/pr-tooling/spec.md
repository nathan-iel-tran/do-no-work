## ADDED Requirements

### Requirement: Review pass binds the reviewer and the head
`review-pass <owner/repo> <pr> <sha> <verdict-file> <reviewer-agent-id>` SHALL, on top of the rules for `VERDICT: PASS` and the PR's current head, exit 1 without posting unless the last line of the verdict file that starts with `Reviewed head` is exactly `Reviewed head: <sha>`. It SHALL exit 2 for a missing argument or a reviewer id that does not match `[A-Za-z0-9_-]{6,64}`. On success the PR comment SHALL begin with a line naming the first 12 characters of `<sha>` and the reviewer id, and the commit status SHALL have the description `independent reviewer PASS on <first 12 characters of sha> by <reviewer id>`. It does not prove a reviewer ran: the id and the head line are supplied by the caller.

#### Scenario: Head line matches
- **WHEN** the verdict file holds `Reviewed head: <sha>` and ends `VERDICT: PASS`, `<sha>` is the PR head and the id is `a1b2c3d4e5f6a7b8c`
- **THEN** the comment and a `success` `independent-review` status are posted, the status description names the 12-character sha and the id, and the exit code is 0

#### Scenario: Verdict written for another head
- **WHEN** the file's last `Reviewed head` line names a different sha, is abbreviated, or is absent
- **THEN** nothing is posted and the exit code is 1

#### Scenario: Missing or malformed reviewer id
- **WHEN** the fifth argument is missing, shorter than 6 characters, or holds characters outside `[A-Za-z0-9_-]`
- **THEN** nothing is posted and the exit code is 2
