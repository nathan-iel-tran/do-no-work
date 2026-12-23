## Why
On 23 Dec 2026 the owner extended the merge grant to every repo. A PR whose CI has not applied `REVIEWED` (a needs-human PR, or a repo with no CI review) may now get `REVIEWED` from the main session and be merged. The condition is that an independent reviewer agent has passed its final head and every check is green. The `post-pr-create` hook still says "leave REVIEWED and the merge to the user", so the owner keeps running reviewed, green merges by hand.

## What Changes
- The no-CI-review message: spawn one reviewer agent on the final head. On PASS with every check green, the main session adds `REVIEWED` in one call, then merges in a separate call with `--match-head-commit <head>`. It never merges a PR that is red, pending or BLOCKed. Implementation agents never label or merge.
- The CI-review message: a `needs-human` PR follows the same independent-review path instead of "stop: a human merges it".
- The unknown-path message: the same wording for the no-CI branch.
- `gate-self-merge` is unchanged and still enforces REVIEWED plus green at merge time.

## Impact
- `claude/hooks/post-pr-create.sh`, `tests/hooks_test.sh`, the `session-hooks` spec and `docs/hooks.md`.
