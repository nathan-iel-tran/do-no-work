## Why
- Merging main into a PR branch moves the head, so the PR needs another full review (a fresh Opus read costs about $1.35) although the PR's own code is unchanged.

## What changes
- `land.sh check --verdict` and `land.sh chain` accept one `Review scope: full` PASS for head A on head H when H is reachable from A by clean merges of the PR's base branch only. `bin/review-pass` applies the same check by calling `land.sh chain`.
- The check runs in a fresh empty repository filled by fetching the PR head and the base branch from GitHub, with user and system git config, replace refs and the caller's environment removed. Each merge must have two parents: the first on the chain back to A, the second an ancestor of the base tip GitHub reports now. `git merge-tree --write-tree` redoes it from its two parents and the result must have no conflict and the commit's own tree.
- Refused: a plain commit, octopus merge, rebase, merge of another branch, missing object, more than 5 merges, git older than 2.38, a merge attribute in any `.gitattributes` of the parents or the merge, a veto, hold or workflow PR (tiered on the PR's diff at H), a saved BLOCK of the PR after A, a failed fetch or API read.
- Output, the `review-pass` comment and status say the PASS was for A and carried to H.

## Impact
- Tier: veto (`land.sh`, `bin/review-pass`, the land skill text). Risk: main's new code can break the PR with no text conflict; CI must be green on H but no reviewer reads the combination. Threat: an edit hidden in a merge commit; any tree that differs from the redone merge is refused.
- Not changed: the review chain, the review cap, the pinned merge head, the required checks.
- Specs: new `land-skill` capability with this requirement.
