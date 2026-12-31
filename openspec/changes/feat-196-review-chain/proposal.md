## Why
- A fresh full review after an earlier PASS still blocks 101 of 260 times (39%) over 1,396 reviewer hand-backs from 24-30 Dec, so every new head is a new draw. About 43 PRs hit 3 or more BLOCKs; the-factory #260 and mac-mini-setup #106 each took 4 to 5 rounds.

## What changes
- `land.sh check --verdict` and `bin/review-pass` accept a chain in place of one full review of the head: one `Review scope: full` PASS, then up to 4 `Review scope: delta since <sha>` PASS links, each based on the previous link's `Reviewed head:`, the last one on the PR head. The chain is given as several verdict files, or as one chain file (first line `Review chain:`, then one path per line).
- Refused with a reason: a gap or base that is not the previous link's head, a link head that is not an ancestor of the PR head, a BLOCK in any link (a BLOCK restarts the chain from a new full review), a delta that touches a veto, hold or workflow path, more than 5 links, a delta without a `Reviewer model:` line naming an Opus model.
- The reviewer card's delta reports gain a `Reviewer model:` line. A single full verdict behaves exactly as before.
- `land.sh chain <owner/repo> <pr> <sha> <verdict>...` is the one implementation; `review-pass` calls it for a chain.

## Impact
- Tier: veto (`land.sh`, `bin/review-pass`). Risk: a delta review can miss a problem outside its delta; the limit of 5 links and the path refusal bound that.
- Not changed: `claude/agents/implementer.md` still spawns later rounds with `model: sonnet`; those deltas clear a round and do not count in a chain.
