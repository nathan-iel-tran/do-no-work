## Why

fix-43: every real engineer run on 17 Dec 2026 (personal-website#257, #258, team-watch#3) ended `failed: no result file`. Claude Code 2.1.336 treats the project's `.claude/` as protected configuration and refuses Write there in `--permission-mode dontAsk`, whatever `--allowedTools` says. The engineers did the work but could not write `.claude/team/result.json`, `pr-body.md` or `.claude/HANDOFF.md`.

## What Changes

- Every per-run engineer file moves to a per-run directory outside the worktree, `$TEAM_STATE_DIR/runs/<key>.io/`, passed with `--add-dir`, exported as `DNW_TEAM_IO` and named in the prompt by absolute path: issue.md, answer.md, review-input.md, settings.json, result.json, pr-body.md, budget-warned, HANDOFF.md.
- `team-dispatch`, `eng.md`, the reviewer prompt and `team-context-budget.sh` use the new paths. Nothing is written into the worktree, so nothing can leak into a commit and no `info/exclude` entry is needed.
- A run started before this change that left files under `.claude/team/` is not resumed from them: it finalises as `failed` (no result file) and is re-run.

## Impact

- Spec: software-team (headless engineer run, run outcome, context budget, agent contract, questions, resume).
- Overlaps the feat-48 PR stack (#88, #95, #89, #92) around the engineer launch; the change is mechanical to rebase.
