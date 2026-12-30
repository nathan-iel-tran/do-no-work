Prune documentation across all active repos and personal-kb to reduce context token overhead. Usage: /prune

Runs at the end of every `/log`, or on its own when startup context is getting heavy.

## What gets pruned

### personal-kb
- `daily-log.md` — rolling 3-day window. Archive entries older than 3 days to `daily-log-archive.md` (prepend, newest first). Keep file under 200 lines.
- `todo.md` — remove all `[x]` completed items from `## to do` and `## high priority`. Append them to `todo-archive.md` under a `## archived YYYY-MM-DD` heading. Keep only `[ ]` items in the active file.
- `notes.md` — trim `## current work` to one line per project: `- project: vX.Y live. Pending: item1, item2`. Drop implementation detail, keep version + key pending items.

### Each active repo with a PLAN.md
- Strip the task checklist body from all **completed phases** — replace with a single `(done — brief summary)` line.
- Keep the full task list only for the **current phase** and **next phase**.
- Keep `## Current State`, `## Future / Nice to Have`, and any phase that is not yet started.

### Each active repo with a CHANGELOG.md
- Verify `## Unreleased` only contains items not yet in a tagged release. If a release has been cut, move those entries into the versioned block.
- No other changes to CHANGELOG.

### Each active repo with a CLAUDE.md
- Remove references to deleted files (check they still exist with Glob before keeping).
- Remove stale "known gotchas" entries that describe bugs already fixed.
- Update version numbers and secret names if stale (cross-check with sites/*.yml and deploy workflows).

## Steps

### 1. Gather context
Identify which repos have been touched recently from the daily-log and notes. Only prune repos that are active — don't touch repos with no recent activity.

### 2. personal-kb pruning
Read daily-log.md, find the cutoff line (entry for date = today - 3 days), archive everything older. Rewrite todo.md keeping only `[ ]` items. Trim notes.md current-work lines.

### 3. PLAN.md pruning (each active repo in parallel)
For every active repo other than personal-kb, first create a worktree on a branch (`git -C ~/Github/<repo> worktree add ../<repo>-prune -b chore-prune-YYYY-MM-DD origin/main`) and make steps 3-5 edits there, never in the primary checkout. For each done phase: replace the full checklist with `## Phase N: Title (done — one-sentence summary)`. Keep current + next phases intact.

### 4. CHANGELOG.md check (each active repo in parallel)
Verify Unreleased section is accurate. Flag anything misplaced but don't restructure if unclear.

### 5. CLAUDE.md cleanup (each active repo in parallel)
Quick pass: dead file references, stale gotchas, outdated secrets/versions. Make targeted edits only — don't restructure.

### 6. Sweep dead worktrees
For every repo under `~/Github` that has linked worktrees (`git -C <repo> worktree list --porcelain` lists more than the main entry), skip directories that are themselves linked worktrees, then run one plain Bash call per repo:

`safe-worktree-remove --sweep <repo>`

Do not chain it with other commands. If it exits 1 (for example no GitHub remote or `gh` failing), report that repo and its message and continue with the next. It removes only worktrees whose branch head is in a merged PR and prunes worktree entries whose directory is gone; every other worktree is kept with a reason. Never use `rm`, `git worktree remove --force` or `git branch -D` directly. `--dry-run` is an option when asked, not the default.

### 7. Commit all changes
Run each command as its own Bash call, never chained.

personal-kb (direct to main, plain non-force push):
1. `git -C ~/Github/personal-kb add -A`
2. `git -C ~/Github/personal-kb commit -m "prune: YYYY-MM-DD rolling window + todo + notes"`
3. `git -C ~/Github/personal-kb push`

Every other repo never gets a push to main. Its edits were made in the worktree from step 3, so:
1. `git -C <worktree> add PLAN.md CHANGELOG.md CLAUDE.md`
2. `git -C <worktree> commit -m "chore: prune docs for context efficiency"`
3. `git -C <worktree> push -u origin <branch>`, then open a pull request with `gh pr create`

### 8. Report
Show line counts before/after for the major files and list what was changed. For the worktree sweep, give the counts per repo (removed, kept, pruned) and the kept lines with their reasons.
