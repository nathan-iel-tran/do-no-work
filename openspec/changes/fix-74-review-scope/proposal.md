## Why
fix-74: a `reviewer` verdict records the head it reviewed but not what it reviewed. `land.sh` and `review-pass` therefore cannot tell a delta re-review (cheap, reads only the diff since a blocked head) from a full-diff review. Open PR 179 made delta rounds cheaper but was blocked twice because a delta PASS on the current head could be handed to the merge gate, so a PR could merge with no full review of its final head.

## What Changes
- The `reviewer` card ends every report with three lines: `Review scope: full` or `Review scope: delta since <full sha>`, `Reviewed head: <full sha>`, `VERDICT: PASS|BLOCK`.
- `land.sh check --verdict` and `review-pass` refuse a verdict whose last `Review scope:` line is missing or not exactly `Review scope: full`. The head check stays.
- The `land` skill keeps PR 179's cheaper rounds: a round after a BLOCK is a delta re-review spawned with `model: sonnet` (the first and the final full-diff reviews run on the card's Opus); its PASS clears that round only; the merge verdict is a fresh full-diff review of the final head.
- Prompts and docs that tell a reviewer how to close a report, or a session how to save a verdict, name the scope line.

Measured saving carried over from PR 179: a delta round went from $0.1927 and 43.2 s to $0.0171 and 9.7 s, about 9.5% to 16% of weekly review cost.

## Impact
- Specs: `pr-tooling` (new requirement: review scope on reviewer verdicts).
- Code: `claude/agents/reviewer.md`, `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `bin/review-pass`, `claude/hooks/post-pr-create.sh`, `claude/agents/implementer.md`, tests, docs.
- Merge-gate code: owner-merge only. Supersedes PR 179.
