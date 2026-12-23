## Why
fix-58. On PR #134 (run 51292971404, head 5bb53b4) the reviewer changed 13 files but ran `claude-review-show.sh diff` on only the 5 code files. It skipped `changelog.d`, `docs/` and `openspec/changes/` files as "not code". `ledger.jq` counts each unshown file as `unseen`, so the check went red (`needs-human: t2, human_floor, unseen`). Repo rules require those files in most PRs, so most PRs would go red. The diff was 294 of 2000 lines; no limit or wrapper skip was involved. The prompt never says prose files are part of the review and gives the model no list of what it must show.

## What Changes
- `claude-review-inputs.sh` also writes `changed-files.txt`, one changed path per line (the same set the wrapper accepts: `BASE_REV...HEAD_SHA`, no rename detection), fenced like the other input files.
- The first-pass prompt names that file as the checklist, says docs, specs, changelog fragments and other prose are reviewed (checked against the code they describe), and says to show every listed file with `diff` before answering.
- Coverage stays strict: no skip class for prose, `unseen` still counts, the ledger is unchanged.

## Non-goals
- No change to `ledger.jq`, `outcome.jq`, the policy or the wrapper.
- No pre-shown bundle: coverage is derived from the model's own tool calls so a report cannot claim what was not seen; counting a file as shown without a call would add a second, separate trust path to the ledger. The checklist keeps the single path and removes the ambiguity that caused the failure.

## Impact
- Review workflow and a trusted script change, so the PR is needs-human. A PR's own review runs the old prompt from `tools-ref` main and may show `unseen` once.
- Specs: `pr-tooling` gains "Review changed-file checklist".
- Code: `scripts/claude-review-inputs.sh`, `.github/workflows/claude-review.yml`, `tests/claude_review_inputs_test.sh`, `tests/claude_review_prompt_test.sh`, docs, `changelog.d/fix-58.md`.
