---
name: autobuild
description: >
  Hands-off feature loop for an OpenSpec repo: scout the repo and its real usage for
  gaps, pick up to 3 features, write and validate an OpenSpec change per feature, build
  them in parallel worktree agents, review each PR, merge on green CI, verify live, log.
  Use when the user says "autobuild", "keep building features", "scout and build",
  "figure out what to build, hands off", or "any other features we can get in" with a
  go-ahead.
---

# autobuild

The user hands the repo over: you choose what to build, build it, merge it, and report
milestones. Every hard rule in `~/CLAUDE.md` still applies. Hands-off changes who decides
*what* to build. It does not loosen the merge condition.

## Preconditions (check before anything)

1. `openspec/config.yaml` exists. If it is missing, stop. Standing autonomy only covers OpenSpec repos.
   Outside one, propose the features and ask.
2. Autonomy is not "go less". If push or merge is blocked, build up to open PRs and stop there.
3. You know where the repo runs live, if anywhere: a run worktree, a deploy target or a CLI skill. Read
   `REPOS.md`, the repo's `TODO.md`, `PLAN.md` `## Current State` + `## Outcome` + `## Signals`,
   `.claude/HANDOFF.md`.

## 1. Scout (you, not agents; keep it short)

```bash
git fetch -q && git log --oneline origin/main -10
gh pr list -R <owner/repo>; gh issue list -R <owner/repo>
ls openspec/changes; sed -n '1,80p' TODO.md
```

**Start from the outcome, not the task list (altitude).** Read `PLAN.md` `## Outcome` (the one
result the repo exists to move) and `## Signals` (the live data that measures it: an MCP tool,
logs, analytics, a read-only db copy). Pull the signal data first. Rank every candidate below by
how much it moves the outcome, not by TODO order. If a repo has no `## Outcome`/`## Signals` block,
draft one from `REPOS.md` + memory `project_*`, show the user, and seed it before scouting further.

**Challenge one belief against the raw data (depth).** Name one assumption the repo is built on and
try to reproduce it from the `## Signals` raw data before picking. If it fails to reproduce, that
gap is the feature. Example: reproduce spending-app's "borrowing capacity" from raw transactions
the way a broker would; the difference from what the app shows is the fix.

Sources of good features, after the outcome ranking, in priority order:
- **Something you just did by hand for the user this session.** A manual step that happened
  twice is the strongest signal.
- Data the code already parses but no output uses yet (grep the model fields against the
  formatters).
- TODO.md items marked as gaps (not "verify live" chores).
- The user's actual goal (memory `project_*`). Ask what would change a decision for them.

**Raise the bar before locking picks (depth).** For each pick, answer Felix Rieseberg's four
questions and fold the answers into the agent spec: (1) what a field-leading pro would do here that
you are not asking for; (2) the rawest material they would start from, not what's already digested;
(3) the specific methods and tools they use (insist on real instruments, not markdown tables where a
database or statistical model is the professional choice); (4) what, other than you or the model,
would prove the result right — name a tool or check the builder can run. State the target as an
unreasonable version (200ms, not "faster") and treat it as solvable.

**Research, every round.** While you scout, run one background research agent (web search, then
fetch primary sources) on how others solve the candidate problems: official docs, tools with
traction, practitioner write-ups, and what backfired. Give it the repo's stack and the 4-6
candidate problems; ask for ranked approaches with links and dates, flagging unverified claims.
Fold the findings into the picks: prefer a proven approach over a homegrown one, drop a
candidate if a maintained tool already does it, and put the sources in each agent spec and the
PR's `## Why`.

Pick **at most 3** features, independent enough to build in parallel. For each one, write one line
on what it does, one on why it matters to the user, and the files it touches. Never pick two features that
touch the same files to run in parallel: split them, serialise them or drop one.
Tell the user the picks in about four lines, then go. Don't wait for approval unless they asked
to approve.

## 2. Set up (you)

- Cut worktrees yourself from `origin/main`. `isolation: "worktree"` branches from the primary
  checkout's HEAD, which is often stale:
  ```bash
  git worktree add -q ../<repo>-<slug> -b NO-TICKET-<slug> origin/main
  ```
  Use the repo's ticket prefix if it has one. `NO-TICKET` is for personal repos.
- **Assign CHANGELOG IDs up front** (`scripts/changelog.sh next feat` when the repo has
  `changelog.d/`, else the next free `feat-N`, `fix-N` from
  `grep -oE "(feat|fix|chore|docs)-[0-9]+" CHANGELOG.md | sort -t- -k2 -n | tail`), and an
  OpenSpec change id per feature. Agents that pick IDs on their own collide.

## 3. Build (parallel agents)

Run one background `implementer` agent per feature (`subagent_type: implementer`), all in a single message.
The card carries the review-before-push loop (a fresh `reviewer` per round, delta only) and the hand-back
format; the rules below still go in the brief. A brief never tells it not to run its own reviewer, and the
`implementer` waits for CI in the foreground only, so paste rule 7 with its foreground form alone. Where a rule
below disagrees with the card on review, push, merging main or the CI wait, the card wins. Use the model
from `~/.claude/rules/pstack-models.md` (`feature` role, currently sonnet). Each prompt must be
self-contained and include:

- The absolute worktree path and branch. Tell it to verify them with `git -C <worktree>` and touch no other checkout.
- The feature spec: behaviour, output format examples, config keys, and edge cases (unknown
  data is shown as unknown, never invented). Name the files to read first for style, plus one
  existing `openspec/changes/<id>/` as the format reference.
- The repo rules, verbatim:
  1. Write the plan, then implement test-first. An independent subagent checks the plan before any code;
     boundary work (`bin/team-*`, hooks, agent cards, install) also gets an independent review of the
     design or spec first. OpenSpec change first; `openspec validate <id> --strict` clean before code;
     tick tasks; re-validate before the PR.
  2. Behaviour tests; functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, default no comments.
     Use the professional instrument the Scout spec named (a real database/model/tool where that is what an expert reaches for, not a markdown-table stand-in), and hit the unreasonable target it set rather than an easy one.
  3. CHANGELOG line (or `changelog.d/<id>.md` fragment) with the assigned ID, TODO follow-ups, README for new commands or config.
  4. Commit `[NO-TICKET] feat: ...` with no co-author or footer.
  5. Before pushing, in parallel: the targeted suites and lint (commands from REPOS.md), `pr-size local`, and one
     independent `reviewer` agent on the local diff (the diff and the feature's `## Outcome`, never your own
     conclusion). Fix what they find and rerun. Push only after the review passes.
  6. Open the PR with the fleet template sections `## What` `## Why` `## Proof` (pasted output)
     `## Risk + rollback` `## Checklist`. Proof is raw, never paraphrased: for every tool the summary names,
     paste `$ <command>`, its full output and `(exit N)`; the summary claims only what that output shows,
     and notes counts that differ under root (CI runs as root). Resolve tool paths first
     (`~/go/bin` for golangci-lint). The CI reviewer blocks on any mismatch (the-factory #197, 7 Dec 2026).
  7. Wait for CI in the background: `CI_WAIT_BACKGROUND=1 ci-wait <PR>` with `run_in_background`, or `CI_WAIT_TIMEOUT=270 ci-wait <PR>`
     in the foreground with a Bash timeout of 300000, calling it again on `timed out` (a foreground Bash call
     is capped at 10 minutes and a subagent's prompt cache expires after 5). Fix and push until every required
     check is green. Merge origin/main in when main moves.
  8. Never rm, push main, merge or label. Don't hit live or external services. A read-only run
     against a *copy* of real state is fine and makes the best Proof.
- Loop until done. The `implementer` hands back once: PR, Head, CI, Review, Tests, Open (the card defines each
  line). It reports early only if blocked on the user or a hard rule, or 3 rounds fail on the same check. An
  agent without the Agent tool hands back `needs review` and has pushed nothing: run one `reviewer` on its
  `Diff` file, and message the agent `PASS` with the reviewer's agent ID, or the findings. Its next
  `needs review` carries `Last reviewed`, `Delta` and `Findings`: resume that same reviewer with `SendMessage`
  (you spawned it and stay running, so its reply reaches you), sending the last reviewed head, the `Delta` file
  and each earlier finding with its status. A `SendMessage` cannot change `model`, so the reviewer you resume keeps
  the model it started on (the card's Opus): these later rounds run on Opus, not Sonnet.

While they run, don't touch their files. Report the launch in a few lines.

## 4. Final review and merge (you, one PR at a time)

The post-create review hook skips PRs opened by sub-agents, so you gate them. Never run two PRs that
touch the same files at once. For each finished PR, in merge order (smallest blast radius first):
1. Run `git status --short` in the worktree: agents leave uncommitted edits. Inspect and discard them;
   never let a later `commit -a` sweep them in.
2. Final-head independent review: spawn one fresh `reviewer` agent with no `model` override (the card's Opus), never the implementer's (it read every
   earlier round), on the PR's head diff and the feature's
   acceptance (the `## Outcome`), never the builder's conclusion. In every repo, give it the hand-back's `Prior findings` content (or `none`) and `Last reviewed head: <full sha>` as step 3 describes. Check for spec scope creep, hidden
   fallbacks, invented data, swallowed errors, output that looks wrong. Fix small issues in that worktree and
   push; a disagreement you can't resolve from the diff goes in the report, not a quiet merge. Skip the judge
   only for a docs-only or baseline PR, except in do-no-work, where every PR gets a final-head reviewer
   because the gate needs the status.
3. In do-no-work, once feat-59 lands, run `review-pass <owner/repo> <pr> <full-head-sha> <verdict-file> <reviewer-agent-id>`
   (on PATH). The verdict file is the reviewer agent's own output, verbatim: the main session never writes
   or edits a verdict. It must end `Review scope: full` (or be the full link of a review chain, `claude/skills/land/SKILL.md`): a delta re-review alone never clears the merge, so the final-head
   reviewer gets no Re-review inputs (no delta file, so no delta scope) but always a `Prior findings` field: the
   content of the file the hand-back's `Prior findings` line names (every finding of every earlier round), or `none`
   and, always next to it, `Last reviewed head: <full sha>` (the SHA on the hand-back's `Review` line), whether or not
   the findings are `none`. Also give it `git diff <last reviewed head>..HEAD` in a file as context: it marks the new code and is not a delta scope, so the verdict still ends `Review scope: full`. That field scope-locks it, and it still ends `Review scope: full`; the lock still blocks on new code added since the last reviewed head that has an error path or new behaviour and no test.
4. Confirm CI is green on that head (`gh pr checks <N> -R <repo>`; `fleet ready` tracks many PRs). Red means fix, never merge.
5. The `claude-review` CI check applies `REVIEWED` when it passes; never add the label yourself
   (a repo with a standing self-label grant in `~/CLAUDE.md` is the only exception). Once the
   label is on and every check is green, merge with one literal PR number:
   `gh pr merge <N> -R <repo> --squash --delete-branch --match-head-commit <reviewed head sha>`, then run `dnw-apply` where the repo's grant says so.
   A repo with a merge queue only enqueues the PR: run `pr-wait-merged <repo> <N>` before step 6 or `dnw-apply`.
   Exit 0 is merged; exit 1 (closed, or dequeued and still OPEN) or 2 (timeout, error) goes in the report with the
   PR link, never counted as merged.
   A `claude-review` finding is a red check: fix and push. A `needs-human` label (T2 paths, a diff over
   the cap, files the reviewer did not open) means a human merges: report the PR and move on.
6. Next PR: merge the new origin/main in, keep both sides of CHANGELOG/README/TODO conflicts, combine code
   conflicts, rerun the suites, push, and wait for CI again.

If the user interrupts or rejects a tool call, stop the loop. Report state as PRs, CI and
what's next, then wait.

## 5. Verify live and close out

- Check every PR is merged, not just enqueued (`pr-wait-merged`), then update the run checkout (`git checkout --detach origin/main` in the run worktree) and run
  each feature once against real data, read-only where possible. Respect the repo skill's
  volume and notification rules. Compare the output with
  what you expected. Anything surprising goes in the report, not a quiet follow-up.
- Remove the feature worktrees with `safe-worktree-remove`. Only do this after their agents have finished.
- Append a dated note to the repo's memory file and to personal-kb `daily-log.md`. Run
  `engraph-enqueue` on both.

## Report (to the user, at the end)

Keep it short and scannable:
- A table of features with their PRs, tests and merged state.
- Real output from the live check.
- Caveats: estimates, untuned rules, unverified live paths.
- One next step.

Offer the next scouting round in one line. Don't start it unasked.
