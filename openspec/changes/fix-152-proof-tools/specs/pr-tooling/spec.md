## ADDED Requirements

### Requirement: Restamping the PR Proof block
`pr-push` SHALL replace in the PR body only the summary line and the `<details><summary>Full output</summary>` block that `pr-proof` wrote, and leave every other line of the Proof section and of the body unchanged. A details block outside a code fence is its own when it holds a `pr-proof: <summary>` footer or directly follows a summary line. When the body has none, it SHALL insert the new block under the `## Proof` heading. Running it twice on the same head SHALL give the same body. It SHALL refuse, before any edit or push, when the body has no `## Proof` section, the tree is dirty or the proof run fails.

#### Scenario: Hand content in Proof
- **WHEN** the Proof section holds a table, receipts, another details block and pr-proof's block
- **THEN** only pr-proof's summary line and details block change

#### Scenario: No block yet
- **WHEN** the Proof section has no pr-proof block
- **THEN** the block is inserted under the heading and the existing text is kept

### Requirement: Counting test results
`pr-proof` SHALL count `ok`, `PASS:` and `FAIL` or `FAIL:` lines, and `N passed, M failed` lines with or without a `Results:` prefix. A summary SHALL win over per-test lines, except that more failing lines than the summary's failed count SHALL be the failure count. Output with no recognised result SHALL exit 2 without printing a block.

#### Scenario: Lines and a summary
- **WHEN** a suite prints `PASS: a`, `PASS: b` and `2 passed, 0 failed`
- **THEN** the summary is `2 ok, 0 FAIL`

#### Scenario: A failure the summary missed
- **WHEN** a suite prints a `FAIL: b` line and `2 passed, 0 failed`
- **THEN** the summary is `2 ok, 1 FAIL` and the exit status is 1
