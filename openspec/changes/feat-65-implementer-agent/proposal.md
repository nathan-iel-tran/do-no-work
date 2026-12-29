## Why
The build-pipeline review of 17 to 24 Dec 2026 (two independent reads of the same transcripts and PR timelines, 90 to 100 PRs) found one cost above the rest in do-no-work: review and fix rounds after the PR opens, 58 to 64 active minutes per change, out of a median 144 from agent start to merged.

- 72% of do-no-work PRs get an independent-review BLOCK after opening (mean 1.2 rounds), each found after a full CI run and routed through the main session. About 90% of BLOCKs are real bugs (logic 92 and trust boundary 61 of 122 reports), so the review stays; it has to run before the push.
- Implementers do not run it. The skill already says to (rule 5, since #132), but the main session's briefs on 23 and 24 Dec say "don't start your own reviewer": 0 of 7 implementers outside one repo reviewed before pushing, against 10 of 10 in that repo (briefs that asked for it), which merged at 0.29 BLOCK rounds and 3 commits (do-no-work: 1.2 rounds). Pushes per implementer: 1.5 with its own reviewer, 3 without.
- 64% of implementers hand back more than once (median 2, mean 2.4, unchanged after the report-once rule); 46 idle gaps over 10 minutes, median 29, waited on the main session; 302 relaunch messages in 7 days. A background CI wait ends the agent's turn and forces a hand-back with CI unsettled.
- Fresh re-reviewers keep finding new items in code an earlier round already read: team-watch #19 went 6 rounds with no blocker ("no blockers, but 4 should-fix"); 69 of 224 reviews were fresh re-review agents, and 9 PRs had chains of 3 or more.
- The same brief is retyped into `general-purpose` agents each time, so the rules drift between runs.

Estimated saving, from the review's medians and not a trial: 14 to 18 minutes per change from the pre-push review (a post-PR round costs about 22, a pre-push one about 6), 10 to 15 from a foreground CI wait and one hand-back, and some of the 10 to 15 the review put on a resumed, delta-scoped reviewer. The card cannot resume one (the trials in `design.md` show a nested agent's `SendMessage` reply goes to the main session), so it keeps the delta rule and gives each fresh reviewer the earlier findings; the cold start per round stays. The owner approved the card on 24 Dec 2026.

## What Changes
- **`implementer`** (`claude/agents/implementer.md`): an interactive agent that takes one task (an OpenSpec change id or a brief), works in its own worktree, writes the test first, runs the repo's targeted then full tests and lint, and before its first push spawns one independent `reviewer` on the diff and fixes until `VERDICT: PASS`. Each later round is a fresh foreground reviewer given the earlier findings word for word, the last reviewed head and the delta file; it never resumes one. After pushing it waits for CI in the foreground, fixes red, re-reviews only the delta and hands back once: PR link, head SHA, CI state, reviewer verdict on that exact head, test summary line. It never labels or merges. With no Agent tool it does not push and hands back `needs review`; the main session then runs the reviewer and resumes that same reviewer with the last reviewed head, the delta file and each earlier finding, which works because the main session spawned it. Where a parent's brief disagrees with the card on review, push, merging main or the CI wait, the card wins.
- **Delta re-review in the reviewer card**: `reviewer.md` gets a `## Re-review` section. When the prompt names the last reviewed head, it checks the earlier findings the prompt lists and the diff since that head only. A new finding outside the delta blocks only when it is high, or medium because the acceptance or a spec requirement is unmet; lower ones go under `Notes` and do not change the verdict.
- **Autobuild** (`claude/skills/autobuild/SKILL.md`): implementation agents are `implementer`, not `general-purpose`; a brief never tells an implementer not to run its own reviewer; the hand-back format is the card's; the main session's final-head review stays and uses a fresh reviewer, not the implementer's.
- `claude/CLAUDE.md.example` Agents section: one line naming `implementer` and that it reviews before its first push.
- Docs (`docs/skills.md` card and the autobuild description, `docs/REFERENCE.md`, `README.md`, `docs/install.md`), tests in `tests/implementer_agent_test.sh`, `changelog.d/feat-65.md`.
- New capability spec `implementer-agent`.

## Non-goals
- No change to the headless `eng` card or its result-file protocol; `eng` is for one GitHub issue on an unattended run.
- No hook, deny rule, CI gate or label. The review-before-push record check (a pre-push stage or a `post-pr-create.sh` warning when a branch has no local review) is a separate change: it touches guard-contract files.
- No PASS-with-notes verdict for a first review, and no change to what a merge accepts: the main session's final-head review, `review-pass` and the merge rule are as they were.
- No small-change lane, keep-alive driver, three-lens first review or `pr-land` command; the review ranks them separately.
- No installer change: both installers already place every `claude/agents/*.md`.

## Impact
- No guard hook, deny rule or `dnw-apply` alert file changes. `claude/agents/reviewer.md` and `claude/skills/autobuild/SKILL.md` are T2 paths, so the PR is `needs-human`.
- What an agent can do afterwards that it could not before: an `implementer` has the Agent tool (which `eng` lacks), and an unrestricted Agent tool can spawn any agent type, not only `reviewer`, including ones that carry other tools; the card tells it to spawn `reviewer` only, and a type allowlist on the tool is not available to a spawned agent today. It still has no permission to label, merge or push the default branch; that is the card's rule and the guard hooks and deny rules still enforce it.
- Already-installed machines need only `dnw-apply`, then a restart of the Claude Code session to see the new card.
