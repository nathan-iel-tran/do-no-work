## Why
- Measured 31 Dec to 2 Jan: 5 of 26 BLOCKs on 11 recent PRs were never saved word for word, so `land.sh` undercounts the review cap; 67 of 215 reviewed heads had more than one reviewer, so `<repo>-<pr>-<sha7>.md` cannot name them all; 3 of 231 verdict files differed from what the reviewer wrote. The builder retypes the report, and that is the weak step.
- `land.sh check` exits on any misnamed non-PASS verdict file of the repository before it looks at the PR number, so one stray file stops unrelated PRs.
- A malformed report (no `Reviewed head`, a bad `Prior:` line, no `Reviewer model:` on a delta) reaches the caller and costs a round later.

## What Changes
- `claude/hooks/review-handback.sh`, wired in the `reviewer` card frontmatter (no settings edit), is a PreToolUse hook on `SubagentHandback`. It refuses a malformed report up to twice per reviewer run and shows the exact line to write; the third hand-back passes. A crash passes the report.
- `bin/review-save <owner/repo> <pr>` copies each delivered reviewer report of the PR, found in the local Claude transcripts by `Reviewed head`, unchanged to `$HOME/.claude/verdicts/<repo-name>-<pr>-<sha7>-<agent-id>.md`. It never overwrites, never edits a report, skips a report already saved word for word, and refuses an unknown transcript format.
- `land.sh check` accepts the agent-id file name and counts a report once however it was saved; `review-pass` refuses a verdict file that is not a delivered report (`review-save --verify`) and adds ` report <first 16 hex of sha256>` to the status description; `team-lander` and `gate-self-merge.sh` accept that description with or without the ending; the land skill, `post-pr-create.sh` and the builder cards say to run `review-save`.

## Requirements replaced
- `Review round ledger` (change feat-194-land-round-ledger): its file-name rule is replaced by the `Verdict file names` requirement.
- `Review pass binds the reviewer and the head` (change fix-63-merge-guards): its status description is replaced by the one in `Review pass checks the transcript`.
- `REVIEWED must come from CI or be backed by a review of the head` (change fix-63-merge-guards) and `Head-bound evidence only` (change feat-190-lander): the description they match is replaced by the same text.
- `Head-bound independent review status` (change feat-59-sha-bound-review) and `Review chain in review-pass` (change feat-196-review-chain): narrowed, review-pass also checks the transcript.
- `Review path hint after PR creation` (changes docs-12-fleet-merge-grant, fix-63-merge-guards, fix-145-ci-wait-cap): the save-by-hand instruction is replaced by `review-save`.
- Not changed: `Head-bound reviewer verdict` (feat-69-land-skill, feat-183-land-tiers), `Review chain verdict` (feat-196-review-chain), `Review scope on reviewer verdicts` (fix-74, chore-230, feat-193) and the reviewer card's three closing lines; the `--verdict` file need not be in the verdicts directory.

## Non-goals
- This stops mistakes, not an agent that edits its own transcript or installed scripts. Real proof needs a reviewer under an account agents cannot use.
- A PR whose reviews were saved by hand before the switch finishes the old way.

## Impact
- New: `claude/hooks/review-handback.sh`, `bin/review-save`, tests. Later in the same change: `bin/review-pass`, `bin/team-lander`, `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `claude/hooks/gate-self-merge.sh`, `claude/hooks/post-pr-create.sh`, the reviewer, implementer and investigator cards, docs.
- Rollback: revert the PR and reinstall.
