## Why
claude-review BLOCKs on ka-chink #252, deltalilac-site #228, japan-eats #15, training-checkin #78, job-autopilot #148 and mcp-hub #67 were not reviews: the reviewer could not read `/tmp/runner/work/_temp/pr-body.md` (`blockReadsOutsideWorkingDirectories`) and the old model-verdict workflow (pin 14bf4f1, still `verdict BLOCK` in the prompt) turned that into a BLOCK. Current main already writes inputs to `.claude-review-input/` in the workspace (fix-24) and decides the outcome in code, so those callers only need a pin bump. What is still missing: when the review job crashes or yields no usable output, the comment reads like any other hold ("Not auto-approved") and does not say the review never ran.

## What Changes
- `claude-review-verdict.sh` records review-did-not-run errors (review job result not success, output missing, empty, invalid JSON or malformed) in the ledger as `did_not_run`.
- The comment adds `**Review did not run: <error>**` under the outcome line. The outcome stays `needs-human`; the label logic is unchanged, so it can never apply REVIEWED.
- No change to `outcome.jq` or `second-outcome.jq` (PR #273 touches them).

## Non-goals
- No change to the pinned callers; they pick this up on a pin bump.

## Impact
- Specs: `pr-tooling` "Reusable review workflow" modified.
- Code: `scripts/claude-review-verdict.sh`, `scripts/claude-review-lib/render.jq`, `tests/claude_review_verdict_test.sh`, `changelog.d/fix-129.md`.
