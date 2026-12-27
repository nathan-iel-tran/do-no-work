## Why
- On 27 Dec 2026 nine PRs hit the 3-round review cap, mostly on findings round 1 could have raised: do-no-work #233 (spec text vs code, surfaced in round 3), #240, #244, #247, #218, team-watch #62 (one missing test), spending-app #296 and #317 (TODO and spec bookkeeping), #318 (same bug class re-appeared), mac-mini-setup #82.
- Each extra Opus round costs about $1.35 plus a builder cycle. Round 1 stops at the first few findings, later rounds find new ones on unchanged code, and the cap is spent on discovery instead of on fixes.

## What Changes
- `reviewer` card: a `## Checklist` section (the only copy). A full review with no earlier findings works through it, reports every finding in one pass, nits included, and ends with `Nothing else found.` before the `Review scope` / `Reviewed head` / `VERDICT` lines.
- `reviewer` card: later rounds are scope-locked. Given earlier findings, it checks only that each is fixed and that the fix introduced no regression. A new finding that is not a real bug (wrong behaviour, security, data loss, an unmet acceptance or spec requirement) goes under `Follow-ups (non-blocking)` and never changes the verdict. The final-head full-diff review keeps the same lock against round 1's findings, passed as `Prior findings`, except for real bugs. This replaces the old `Notes` section and the old "outside the delta counts only if high" rule.
- `implementer` card: runs the reviewer card's `## Checklist` on its own diff before the first push and before asking for round 1, and fixes every instance of a named finding class across the diff, not only the cited line. The 3-round cap and the delta-review rule are unchanged.
- `autobuild` and `land` skills: the final-head reviewer still gets no last reviewed head or delta, and may get `Prior findings`.

## Non-goals
- No change to `review-pass`, `land.sh` or the CI `claude-review` check: they read the same three closing lines.
- `investigator` does not brief reviewers itself, so its card is unchanged.

## Impact
- `claude/agents/reviewer.md`, `claude/agents/implementer.md`, `claude/skills/autobuild/SKILL.md`, `claude/skills/land/SKILL.md`, `docs/skills.md`, `tests/reviewer_agent_test.sh`, `tests/implementer_agent_test.sh`, `changelog.d/chore-230.md`.
- Specs: new `reviewer-agent` capability; on the unarchived `implementer-agent` capability from feat-65, one ADDED requirement (self-review) and one MODIFIED requirement, "Fresh reviewer per round, delta only", whose "outside the delta counts only when high" rule and `Notes` list it replaces with the real-bug rule and `Follow-ups (non-blocking)`. It archives after feat-65. fix-97's review-cap requirement is not contradicted.
