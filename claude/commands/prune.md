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

### 3. Check each active repo (read-only)
For every active repo other than personal-kb, change nothing yet. Run `git -C ~/Github/<repo> fetch origin`, then read the `origin/main` copy of each file that exists (`git -C ~/Github/<repo> show origin/main:PLAN.md`, likewise `CHANGELOG.md` and `CLAUDE.md`) and list the edits it needs:
- PLAN.md: each done phase whose full checklist is still there.
- CHANGELOG.md: entries under Unreleased that are already in a tagged release. Flag anything unclear in the report instead of listing it as an edit.
- CLAUDE.md: dead file references, stale gotchas, outdated secrets or versions.

A repo with no edits to make gets no worktree and no branch: report it as "nothing to prune". Skip a repo that already has an open prune pull request (`<owner>/<repo>` comes from `git -C ~/Github/<repo> remote get-url origin`; `gh pr list -R <owner>/<repo> --state open --json headRefName --jq '.[].headRefName'` prints a branch starting with `chore-prune-`) and report that PR instead of opening a second one.

### 4. Edit in a prune worktree (each repo that needs edits, in parallel)
Take one `<stamp>` for the whole run from `date +%Y%m%d-%H%M%S`, so a second run on the same day never reuses a path or a branch. For each repo with edits listed in step 3, never edit the primary checkout:

`git -C ~/Github/<repo> worktree add ../<repo>-prune-<stamp> -b chore-prune-<stamp> origin/main`

`<worktree>` below is `~/Github/<repo>-prune-<stamp>`. Make the listed edits there and only there:
- PLAN.md: replace each done phase's checklist with `## Phase N: Title (done — one-sentence summary)`. Keep current + next phases intact.
- CHANGELOG.md: move the released entries into their versioned block. Don't restructure.
- CLAUDE.md: targeted edits only — don't restructure.

### 5. Commit all changes
Run each command as its own Bash call, never chained.

personal-kb (direct to main, plain non-force push):
1. `git -C ~/Github/personal-kb add -A`
2. `git -C ~/Github/personal-kb commit -m "prune: YYYY-MM-DD rolling window + todo + notes"`
3. `git -C ~/Github/personal-kb push`

Every other repo never gets a push to main. For each worktree made in step 4, run `git -C <worktree> status --porcelain`.

If it prints nothing, the edits came to nothing: remove the worktree and its branch with one call and report "nothing to prune" for that repo.

`safe-worktree-remove <worktree> --branch`

Otherwise:
1. `git -C <worktree> add -u` (stages only tracked files that changed, so a repo without one of the three files is fine)
2. `git -C <worktree> commit -m "chore: prune docs for context efficiency"`
3. `git -C <worktree> push -u origin chore-prune-<stamp>`, then open a pull request with `gh pr create`

If the commit, the push or `gh pr create` fails, leave the worktree in place and report the repo, the worktree path and the error. When a pull request was opened, the sweep removes the worktree on a later run once it is merged. When none was opened, the worktree stays until it is dealt with by hand: step 3 will not see it, and the sweep keeps it.

### 6. Sweep dead worktrees
For every repo under `~/Github` that has linked worktrees (`git -C <repo> worktree list --porcelain` lists more than the main entry), skip directories that are themselves linked worktrees, then run one plain Bash call per repo:

`safe-worktree-remove --sweep <repo>`

Do not chain it with other commands. If it exits 1 (for example no GitHub remote or `gh` failing), report that repo and its message and continue with the next. It removes only worktrees whose branch head is in a merged PR and prunes worktree entries whose directory is gone; every other worktree is kept with a reason. Never use `rm`, `git worktree remove --force` or `git branch -D` directly. `--dry-run` is an option when asked, not the default.

### 7. Report
Show line counts before/after for the major files and list what was changed, the repos with nothing to prune, and each prune pull request opened or already open. For the worktree sweep, give the counts per repo (removed, kept, pruned) and the kept lines with their reasons.
