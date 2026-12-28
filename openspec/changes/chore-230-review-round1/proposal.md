## Why
- On 27 Dec 2026 nine PRs hit the 3-round review cap, mostly on findings round 1 could have raised: do-no-work #233 (spec text vs code, surfaced in round 3), #240, #244, #247, #218, team-watch #62 (one missing test), spending-app #296 and #317 (TODO and spec bookkeeping), #318 (same bug class re-appeared), mac-mini-setup #82.
- Measured from 503 full Opus reviewer verdicts in session transcripts, 26-28 Dec: a full review ends BLOCK 54% of the time (270/503), and the rate does not fall with the review's ordinal on a change (56%, 55%, 54%, 47%, 46%, 50% for the 1st to 6th+).
- About 83% of those BLOCKs (223/270) carry exactly one finding: the reviewer stops at the first one.
- A head that already held a full Opus PASS, reviewed again by a fresh full reviewer with no code change, came back BLOCK 9 times out of 27.
- On the 14 PRs that hit the cap on 27 Dec, 30 BLOCK rounds came after round 1: 13 were defects already in the diff round 1 read, 8 were in the fix's new code (4 of them only a missing or weak test for the fix), 4 were bookkeeping, 2 were a missing test for unchanged correct code, 3 were process (a stale head reviewed again, a merge-order dependency).
- Each extra Opus round costs about $1.35 plus a builder cycle. Round 1 stops at the first few findings, later rounds find new ones on unchanged code, and the cap is spent on discovery instead of on fixes.

## What Changes
- `reviewer` card: a `## Checklist` section (the only copy). A full review with no earlier findings works through it, reports every finding in one pass, nits included, and ends with `Nothing else found.` before the `Review scope` / `Reviewed head` / `VERDICT` lines.
- `reviewer` card: later rounds are scope-locked. Given earlier findings, it checks only that each is fixed and that the fix introduced no regression. A new finding that is not a real bug (wrong behaviour, security, data loss, an unmet acceptance or spec requirement) goes under `Follow-ups (non-blocking)` and never changes the verdict. The final-head full-diff review always carries a `Prior findings` field (every finding of every earlier round, or `none` with the head that earlier passed); a prompt with that field, `none` included, keeps the same lock, so a clean round 1 no longer turns the final-head reviewer into an exhaustive first review. Only a prompt with no last reviewed head, no earlier findings and no `Prior findings` field is a first review. New code in the delta since the last reviewed head that adds an error path or new behaviour with no test covering it blocks like a real bug in every scope-locked review, so code added after a clean round 1 cannot pass untested. This replaces the old `Notes` section and the old "outside the delta counts only if high" rule.
- `implementer` card: runs the reviewer card's `## Checklist` on its own diff before the first push and before asking for round 1, and fixes every instance of a named finding class across the diff, not only the cited line. The 3-round cap and the delta-review rule are unchanged.
- `implementer` card: keeps every reviewer finding of every round verbatim in one file in its `mktemp -d` directory and names it in a new hand-back line, `Prior findings: <absolute path, or none>`.
- `autobuild` and `land` skills: the final-head reviewer still gets no last reviewed head or delta and always gets `Prior findings`, the content of that file or `none` and the head that passed.

## Non-goals
- No change to `review-pass`, `land.sh` or the CI `claude-review` check: they read the same three closing lines.
- `investigator` does not brief reviewers itself, so its card is unchanged.

## Impact
- `claude/agents/reviewer.md`, `claude/agents/implementer.md`, `claude/skills/autobuild/SKILL.md`, `claude/skills/land/SKILL.md`, `docs/skills.md`, `tests/reviewer_agent_test.sh`, `tests/implementer_agent_test.sh`, `changelog.d/chore-230.md`.
- Specs: new `reviewer-agent` capability; on the unarchived `implementer-agent` capability from feat-65, one ADDED requirement (self-review) and one MODIFIED requirement, "Fresh reviewer per round, delta only", whose "outside the delta counts only when high" rule and `Notes` list it replaces with the real-bug rule and `Follow-ups (non-blocking)`. It archives after feat-65. fix-97's review-cap requirement is not contradicted.
