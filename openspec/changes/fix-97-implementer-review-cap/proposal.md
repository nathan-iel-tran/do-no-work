## Why
fix-97: review rounds run past the owner's cap of three per PR. Over 24-26 Dec 2026, 104 worktrees were reviewed in 314 reviewer runs: 30 worktrees (29%) took more than three runs, 17 more than four, the worst 19, 16, 12, 12 and 10. 101 runs (32%) came after round three. The `implementer` card ends a run early only on three BLOCKs of the same finding, so a builder that gets a different finding each round never stops.

A PR body also goes stale after later pushes: CI's review blocked a PR on 24 Dec on a test count in Proof that an earlier head had produced, and a rerun still read the old body.

## What Changes
- The `implementer` card caps a PR at three BLOCK verdicts in total, before and after the push together, whatever the findings. At the third it starts no fourth round, does not push that head and hands back early with `Blocked: review cap` and each open finding. The same class of finding in two rounds means the approach is wrong and is reported in `Blocked`.
- A delta that after a pass changes only files under `changelog.d/` or `docs/` takes no new round: it is pushed and named under `Open`.
- Before each later push, when the Proof counts or anything else the PR body states has changed, the implementer regenerates Proof with `pr-proof` on the local head, updates the body with `gh pr edit --body-file`, then pushes.

## Impact
- Specs: `implementer-agent` (unarchived, from feat-65; this change modifies two of its requirements, so it archives after feat-65).
- Code: `claude/agents/implementer.md`, `tests/agent_card_fixes_test.sh`, `docs/skills.md`, `changelog.d/fix-97.md`.
