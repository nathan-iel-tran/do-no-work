## Why
Builders pushed a commit and then regenerated the PR body Proof. CI's `claude-review` reads the body when the push event fires (the caller does not trigger on `edited`), so it saw a Proof naming the previous head and raised "proof stale", costing another commit and review round (the-factory #260, mac-mini-setup #106). The implementer card only asked for a refresh "when the counts changed", so docs-only commits skipped it though the head SHA in the body was wrong. #260's pasted Go proof was also marked `(cached)`.

## What Changes
- New `bin/pr-push`: runs the proof command through `pr-proof` stamped with the local head (Go tests get `-count=1`), rewrites the body's `## Proof` block in place with `gh pr edit --body-file`, then pushes.
- The implementer card sends every push after the first through `pr-push`, unconditionally.

## Non-goals
- No change to hooks, guards, `land.sh`, `review-pass`, review policy or any workflow.
- Not used for the first push (there is no PR yet).

## Impact
- Specs: `pr-tooling` gains "Proof-stamping push".
- Code: `bin/pr-push`, `tests/pr_push_test.sh`, `claude/agents/implementer.md`, docs, `changelog.d/feat-195.md`.
