## Why

fix-152. A replay on 2 Jan 2027 found two defects that forced hand repair of PR bodies (spending-app #352, do-no-work #343):
- `pr-push` deleted everything from `## Proof` to the first closing `</details>`, so a builder's table or live-check receipt in Proof was lost, and it refused a Proof with no details block.
- `pr-proof` counted neither `PASS:` lines nor bare `N passed, M failed` summaries, so suites that print them needed a sed wrapper.

## What Changes

- `pr-push` replaces only the blocks `pr-proof` wrote: the summary line and the `<details><summary>Full output</summary>` block. A details block is its own when it is outside any code fence, opens with the `Full output` summary, and either holds a footer line `pr-proof: <summary>` or directly follows a summary line (`N ok, M FAIL[, exit E], head SHA`). That covers bodies written by the current `pr-proof` and by earlier `pr-push` runs. The summary line replaced is the one directly above the block, else the one equal to the footer. Everything else in the Proof section and the body is untouched. With no such block it inserts the whole block under the `## Proof` heading. It still refuses when the body has no `## Proof` section.
- `pr-proof` counts `PASS:` and `FAIL:` lines with the `ok` and `FAIL` lines, and bare `N passed, M failed` lines like `Results:` lines. The ok count keeps the order of preference, so nothing is counted twice; the failure count is the largest any form gives, so no summary hides a failure another form printed (`FAIL: 0` is ignored). Output with no recognised result is still refused.

## Impact

- `bin/pr-push`, `bin/pr-proof`, `tests/pr_push_test.sh`, `tests/pr_proof_test.sh`, `docs/scripts.md`, `openspec/specs/pr-tooling/spec.md` (via delta), `changelog.d/fix-152.md`.
- The pr-push test "Proof without details: refuses" becomes "inserts the block": the refusal is the defect.
