## Why
PRs opened by `review-pin-bump` fail the fleet's own gates. On six fleet repos: `pr-template` rejects a `## Why` that starts with prose, `comment-check` rejects the trailing `# do-no-work <short>` comment (and the tool adds it where the caller had none), and `claude-review` BLOCKs for the missing per-PR CHANGELOG entry and a proof section that restates the diff. An archived repo also reports `FAILED(write)` instead of a skip.

## What Changes
- Never writes a comment on the `uses:` line and removes an existing trailing comment when it rewrites the SHA.
- Adds one `chore-N` line to the repo's `CHANGELOG.md` (read raw, written via JSON on stdin) and titles the commit and PR `[chore-N] ci: bump claude-review to do-no-work <short>`; repos without a CHANGELOG keep `[NO-TICKET]`.
- PR body: `## Why` starts with the ID; `## Proof` is real output (commit subject from the source repo, SHA grep counts) in a `<details>` block.
- Archived repos report `skip(archived)` before any read or write.
- Refreshing an open PR updates its title and body and never adds a second CHANGELOG line.

## Non-goals
- No change to how the pin lines or the owner are rewritten, or to stale-PR reporting.

## Impact
- Specs: `pr-tooling` gains "Review pin bump gates".
- Code: `bin/review-pin-bump`, `tests/review_pin_bump_test.sh`, `docs/scripts.md`, `docs/operations.md`, `changelog.d/fix-21.md`.
