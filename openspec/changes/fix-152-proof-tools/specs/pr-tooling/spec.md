## ADDED Requirements

### Requirement: Restamping the PR Proof block
This requirement SHALL replace the replace-from-heading-through-`</details>` and refuse-without-`</details>` rules of the requirement `Proof-stamping push` (change `pr-push`); its other rules (run CMD through `pr-proof` with `--sha`, `-count=1`, push exactly the stamped head) stand. `pr-push` SHALL replace in the PR body only the summary line and the `<details><summary>Full output</summary>` block that `pr-proof` wrote, and leave every other line of the Proof section and of the body unchanged. A details block outside a code fence, closed by a `</details>` before any further unfenced `<details>`, is its own when it holds a `pr-proof: <summary>` footer or directly follows a summary line. When the body has none, it SHALL insert the new block under the `## Proof` heading. Running it twice on the same head SHALL give the same body. It SHALL refuse, before any edit or push, when the body has no `## Proof` section, the tree is dirty or the proof run fails.

#### Scenario: Hand content in Proof
- **WHEN** the Proof section holds a table, receipts, another details block and pr-proof's block
- **THEN** only pr-proof's summary line and details block change

#### Scenario: No block yet
- **WHEN** the Proof section has no pr-proof block
- **THEN** the block is inserted under the heading and the existing text is kept

### Requirement: Counting test results
This requirement SHALL replace the count extraction rules of the requirement `Machine-made PR Proof` (change `feat-70-pr-proof`) where they differ. `pr-proof` SHALL take the ok count from the first of these forms found: the `tests/run-all.sh` table, a pytest or jest summary (summed when several), `node --test` totals, `N passed, M failed` lines with or without a `Results:` prefix (summed), `ok` and `PASS:` lines. A TAP `not ok` line adds to the failure count only. It SHALL take the failure count as the largest any form gives, in every case: `FAIL`, `FAIL:` and `not ok` lines count one each, a `FAIL: 0` line and a numeric `PASS: N` line are ignored, and no summary of one form hides a failure another form printed. The run-all table has no exception. Output with no recognised result SHALL exit 2 without printing a block, and a non-zero failure count SHALL make it exit 1 when the command exited 0.

#### Scenario: Lines and a summary
- **WHEN** a suite prints `PASS: a`, `PASS: b` and `2 passed, 0 failed`
- **THEN** the summary is `2 ok, 0 FAIL`

#### Scenario: A failure the summary missed
- **WHEN** a suite prints a `FAIL: b` line and `2 passed, 0 failed`, or a node summary with `fail 0`, or a pytest summary, or a passing run-all table
- **THEN** the failure count is at least 1 and the exit status is 1

#### Scenario: Same form twice
- **WHEN** a pytest, jest, node, `N passed, M failed` or run-all table summary appears twice and the first reports a failure
- **THEN** the counts are summed and the failure count is at least 1

#### Scenario: Totals line
- **WHEN** a suite prints `FAIL: 0`
- **THEN** it is not counted, and `FAIL: 3` counts as a failure
