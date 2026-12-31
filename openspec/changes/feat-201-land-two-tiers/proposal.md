## Why
- On 31 Dec 2026 a wording-only PR and several test-only PRs each needed an owner-run merge script that the owner was running unread. The file count and the test file names, not the content, caused the ask.
- The owner's merge rule is now two-way: merge automatically, or ask. The 12 hour veto window is gone, and nothing merges because time passed.

## What changes
- `land.sh check`: an auto-tier PR of any size needs no intent card; it is READY on a full-diff PASS and green checks. The "more than 3 files" card rule is removed.
- A veto-tier PR is answered exactly like a hold-tier PR: an intent card with the owner's go, a review PASS on the head, then `HOLD-WAIT` until an approver's `yes` for that head. `VETO-WAIT`, the `veto: ready at` line, exit 5 and the 12 hour clock are removed. The labels `veto` and `hold` stay in the `tier:` line and the `NEEDS-*` lines as the reason for asking; both ask.
- Test files: a path is exempt from the built-in hold names only when it is a recognised test file (explicit basename patterns) in a test directory, has no hold-named directory, and is not on a deny list of guard, merge-gate, hook, workflow, fixture and review suites. The policy's `owner_only` and `human_floor`, and every guard (veto) name, still apply to it. Anything else still asks.
- `bin/fleet-digest` drops the veto-window section and also skips a card with `Tier: ask` in the spot-check.
- `SKILL.md`, `docs/skills.md`, `docs/config.md`, `docs/scripts.md` and the `owner-only-workflow-refused` eval describe the two-way rule.

## Stricter readings chosen
- Every path that was veto asks for the owner's yes at merge (stricter than before).
- A rename is judged by both its old and new path, so moving a guarded or sensitive file under a test directory still asks.
- A test file with a hold-named directory, or whose name is on the deny list, still asks.
- A go'd card's `Files` still bound any auto PR that has one, so a card the owner approved for some files never covers more.
- A card with a recorded owner `no` or `veto` still refuses an auto PR.

## Non-goals
- No change to the workflow detector, the review chain, the round ledger, the head pin or the reviewer rules.
- Open PRs #270, #267 and #239 also edit this skill; the later one to merge resolves the conflict.

## Impact
- Merge-gate code: this PR asks the owner.
