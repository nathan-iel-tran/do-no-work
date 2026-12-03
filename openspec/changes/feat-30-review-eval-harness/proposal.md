## Why
Phase 2 of the AI PR review plan. Every later change to `claude-review` (policy in code, cross-model verifier, scan-then-deep triage, negative memory) has to be judged on this fleet's own history, not on vendor numbers. No instrument exists. Recall needs known defects: PRs the fleet later reverted or fixed, replayed at their original base and head. Precision needs a human to label what the reviewer flags on PRs that stayed clean.

## What Changes
- New `scripts/review-eval/review-eval` (bash, jq, git, gh) with `mine`, `run`, `score`, `report`, `sheet`, `reviewer` and `stats`.
- `mine` builds a recall set from reverts, then from fix PRs whose removed or changed lines blame back to an earlier squash-merged PR, and a precision set of PRs with no revert or fix touching them for 90 days. Each recall case records repo, introducing PR, base and head SHA, the defect location mapped onto the introducing head, and a one-line description.
- `run` replays a reviewer on a case in an isolated repo that holds only history up to the head, N times, with turn, budget and wall-clock caps, and records findings, tokens and time.
- `score` checks with a separate judge `claude -p` whether any finding covers the known defect within 10 lines and semantically. `report` gives recall overall, by PR-size bucket, by repo and by kind, with run-to-run variance. `sheet` writes the hand-labelling sheet for Important findings on the precision set.
- A thin reviewer adapter reads the prompt, model, tools and output schema from a `claude-review` workflow at any git ref, and normalises both the current string findings and the structured findings of the review-policy change.
- Tests with recorded git and gh fixtures, a stubbed judge and a shimmed `claude`; no network, no model calls.

## Non-goals
- No cross-model verifier, scan-then-deep, negative-memory filter, mutation seeding or merge-time metrics: later phases, judged by this harness.
- Precision is not auto-scored; the harness only produces the sheet.
- No edit to `claude-review.yml` or any `claude-review-*` script; the adapter only reads them.
- No dataset, case, diff or finding from a private repo is ever stored in this repository.
- No parallel runner and no non-squash merge support in this change.

## Impact
- Touches no guard hook and no deny rule. An agent can afterwards spend model usage replaying reviews and read PR metadata through `gh`; it gains no new write power on GitHub or on any clone.
- An installed machine needs nothing: the tool runs from a checkout and is not installed.
- Specs: new capability `review-eval`.
- Code: `scripts/review-eval/`, `tests/review_eval_test.sh`, `tests/fixtures/review-eval/`, docs, `changelog.d/feat-30.md`.
