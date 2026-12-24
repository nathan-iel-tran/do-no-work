## Why a new card and not `eng` or a `general-purpose` brief
- `eng` is headless: one issue, a fenced `issue.md`, a run directory, a `result.json`, and "do not wait for CI or review". Its safety rests on that single protocol, and it has no Agent tool. An interactive mode would be text an issue could argue itself into, as feat-64 found for `designer`.
- A `general-purpose` agent gets whatever brief the main session types that day. The review found the brief itself dropping the pre-push review. A card keeps the rules in one file that a test pins.

## Tools and the nesting question
The card lists `Read, Edit, Write, Glob, Grep, Bash, Agent, SendMessage`. `Agent` spawns the reviewer; `SendMessage` resumes it by agent ID for later rounds. Nesting is a runtime feature, not a card feature, so the card carries a defined fallback and the trial below says which path ran.

Fallback when the host gives a spawned agent no Agent tool, or refuses the spawn: the implementer does not push. It hands back `needs review` with the worktree, base and local head SHAs, the diff file and the test line. The main session runs one `reviewer` on that diff file, and on BLOCK resumes the implementer with `SendMessage` (the findings); the implementer fixes, commits, writes the delta file and hands back `needs review` again; the main session resumes the same reviewer with the delta. On PASS the main session tells the implementer to push and continue from "After the push". The invariant is the same in both paths: no head is pushed without a PASS on it, and one reviewer sees the whole PR. The fallback is a stated contract, not a workaround that hides a failure: an implementer that cannot nest says so in its hand-back instead of pushing unreviewed.

## The reviewer sees a file, not a pasted diff
The reviewer has Read, Grep and Glob only, so it cannot run `git diff`. A first diff over 500 lines pasted into a prompt is slow and costs the implementer's own context. `git diff --output=<file>` writes the diff without a shell redirect (the hard rules forbid redirects in agent commands), into a `mktemp -d` directory outside the worktree so nothing is staged. The prompt carries the path. Round N+1 writes a second file holding only the delta since the last reviewed head, which is also what the reviewer is told to read.

## Re-review rules live in the reviewer card
A message to a resumed agent is only a prompt, and a prompt can be lost or reworded. The delta rule (earlier findings plus the diff since the last reviewed head; new finding on unchanged code only if high) is therefore a section of `reviewer.md`, and the implementer's message only supplies the inputs. The first review stays full and any finding in it still blocks.

"High" is defined once, in the reviewer card: a security issue, data loss, or the task's acceptance or a spec requirement left unmet. Everything else the reviewer sees in unchanged code is `Notes`, which the implementer reports under `Open` and never fixes in the same PR. This is the answer to team-watch #19 (6 rounds on should-fix items in code earlier rounds had passed) without changing what a merge accepts: the first review of a head by a fresh reviewer, which the main session runs on the final head, still blocks on any finding.

## One push per round, review before each push
The implementer reviews the delta before each push rather than in parallel with CI. A red CI head costs a new head and a new review anyway, and review-before-push keeps one invariant that the hand-back can state: the final head is exactly the head the reviewer passed. The cost is about a minute of reviewer time per round (median reviewer run 1.0 min). It follows the "one push per round" rule in the autobuild skill.

## Hand-back format
Six lines, no preamble, so the main session can act without reading prose: `PR`, `Head`, `CI`, `Review`, `Tests`, `Open`. The verdict is written `PASS` or `BLOCK` on a `Review` line and never as a bare `VERDICT:` line, so nothing that parses reviewer verdicts mistakes an implementer's report for one.

The implementer's reviewer saw every earlier round, so its PASS is not the main-session gate. The main session still spawns a fresh `reviewer` on the final head and feeds `review-pass` from that reviewer's own output. That is the point of the split: the implementer's reviewer lowers the number of rounds, the fresh one decides the merge.

## Early hand-back
Three triggers and no others: blocked on the owner, a hard rule would break, three rounds failed on one check or finding. The report uses the same lines plus `Blocked`, so the parent reads one format. This matches the autobuild skill's existing "report early only if" sentence, which the skill now points at the card for.

## Room for the next pipeline changes
The owner approved more pipeline work (24 Dec 2026) that is built later, through this card, and not here. The card is shaped so those changes edit one place each:
- **PASS+NOTES verdict**: the card tests for a verdict line that begins `VERDICT: PASS`, so `PASS+NOTES` is a pass without a card edit, and notes already have one destination, `Open`. `reviewer.md` `## Re-review` already keeps a `Notes` list for lower findings on unchanged code; that change widens it to first reviews and teaches `review-pass` the new verdict.
- **Parallel review lenses**: the card keeps one record per reviewer (agent ID, lens, head last read) and passes a round when every record passes; the hand-back has one `Review` line per reviewer. One reviewer without a lens is today's default, and lenses add records, not new steps. The card does not say how lenses are chosen: that belongs to the autobuild skill and the parent's prompt.
- **Reviewer at push, keep-alive, `pr-land`, small-change lane**: all main-session or skill rules. The card's hand-back is the input they read, and it does not change.

## Autobuild edits, kept off the lines PR #145 touches
#145 (feat-62) edits rules 5 and 7 and the step 4.6 line of the skill. This change edits the agent-type sentence that opens step 3, adds the "never tell it not to review" and the final-head fresh-reviewer sentences, and replaces the closing "Loop until done" lines. Rule 5 already requires the pre-push review and needs no change; rule 7's "background or foreground" is superseded by the card's foreground-only rule, which the new sentence states in the skill without editing rule 7. When #145 lands first this change rebases onto it; if it does not, the two touch different lines.

## Trial
Two parts, because they answer different questions.
1. Nesting probe: from an already spawned agent, spawn a `reviewer`, then resume it by agent ID and ask what it said in round 1. This shows whether spawned agents hold Agent and SendMessage and whether a resumed reviewer keeps its context.
2. The card itself, with its own tool list, on a tiny real task (a docs typo) in a throwaway worktree that is never pushed: it must run the pre-push review before any push, resume the same reviewer for a second round, and end with the six-line hand-back. A card whose tool list is not honoured by the host is reported as such, with the fallback tried.

What the trials showed is recorded below after they ran.
