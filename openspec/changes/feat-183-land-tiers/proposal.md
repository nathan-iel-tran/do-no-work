## Why
- On 27 Dec 2026 the owner approved owner-merge PRs unread (do-no-work #233, team-watch #60, ori-bot #331 and #329) and 9 PRs stalled waiting on owner merges. An allowlist that answers "owner merge" for everything it does not know sends the owner a flood, and the approvals stop meaning anything.
- The fleet merge grant now tiers a PR by what it touches: auto lands on the usual review, veto lands after the owner's go on an intent card and a 12 hour window in which the owner can still veto, hold lands only after the owner's `yes` on the exact head.

## What changes
- `claude/skills/land/land.sh` replaces the allow, other, sensitive, guard and workflow classes with the tiers auto, veto and hold chosen by path, branch, policy and a workflow-weakening detector, and prints `tier:` after the `head:` line. `classify` prints a tier.
- `OWNER-MERGE` is replaced by `NEEDS-CARD` (exit 4), plus `VETO-WAIT` (exit 5) and `HOLD-WAIT` (exit 6); the line formats are fixed by the approval-flow contract that `bin/fleet-digest` and the ori-bot reply writer parse.
- The intent card (a PR comment) and the owner reply comments are read from the PR; their authors must be approvers (policy key `approvers`, default the `gh` user).
- Veto and hold PRs take their review evidence from an `independent-review` success status on the head, or a full `--verdict` PASS; the CI `REVIEWED` label never counts for them.
- Reused from the superseded PR #233: the routing-only `claude-review / review` failure rule, and the widened guard list.
- Requirements replaced, by name: feat-69 "Land check" (path and allowlist scenarios and the OWNER-MERGE line) and "Head-bound reviewer verdict" are MODIFIED; feat-71 "Land check" is MODIFIED and "Path classes" REMOVED; chore-219 "Merge grant split in path classes" REMOVED; chore-221 "bin scripts under the land grant" REMOVED. The land-skill capability exists only in unarchived changes, so the delta is written against their combined result and the older change folders are left as they are.
- `SKILL.md`, `docs/skills.md` and `docs/config.md` describe tiers, the card, the timers and `approvers`; the allowlist prose is gone.

## Non-goals
- No change to `claude-review`, `review-pass`, `policy-merge.jq` or any workflow. A repo policy with an `approvers` key is rejected by the current `policy-merge.jq` until a follow-up teaches it the key; the default approver needs no key.
- `land_allow` is still accepted and validated, and no longer has any effect.

## Impact
- Merge-gate code: this PR is tier veto.
- Overlaps the open PRs #243 and #229, which also edit `land.sh` and `tests/land_test.sh`; the later one to merge resolves the conflict. #233 is superseded.
