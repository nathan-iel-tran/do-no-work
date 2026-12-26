## ADDED Requirements

### Requirement: Worktree sweep
`safe-worktree-remove --sweep [--dry-run] [<repo-path>]` SHALL remove every linked worktree of a repo whose PR is merged. The repo path defaults to the current directory and may be the main checkout or any worktree of it. It SHALL run `git worktree prune` in the main checkout (`git worktree prune --dry-run` with `--dry-run`) and count the entries pruned, ask GitHub once with `gh pr list --state merged` for each merged PR's head branch and head commit, and treat a linked worktree as a candidate only when it is on a branch and a merged PR exists whose head branch equals that branch and whose head commit equals the worktree's HEAD. A detached HEAD, no PR, an open or closed-unmerged PR, and a merged PR whose head commit differs SHALL each keep the worktree untouched. A candidate SHALL go through the same refusals as the single-path mode (locked, uncommitted or untracked changes, a process using it as its working directory), implemented once for both modes, and SHALL never be removed with `--force`; a candidate that passes SHALL be removed with `git worktree remove` and its local branch deleted. The main checkout SHALL never be a candidate. With `--dry-run` nothing SHALL be pruned, removed or deleted. It SHALL print one line per worktree, `removed <path>`, `would remove <path>` or `kept <path>: <reason>`, then `sweep: <n> removed, <n> kept, <n> pruned` (`would remove` in place of `removed` with `--dry-run`), and exit 0 whenever the sweep ran. It SHALL exit 1 with `safe-worktree-remove: <reason>` on stderr for a usage error, a path that is not a git repo, or a missing or failing `gh`. `--help` and `-h` SHALL print usage and exit 0.

#### Scenario: Merged and matching head
- **WHEN** a clean linked worktree is on branch `b` and a merged PR has head branch `b` and a head commit equal to the worktree's HEAD
- **THEN** it is removed, its local branch is deleted and `removed <path>` is printed

#### Scenario: Head differs
- **WHEN** a merged PR exists for the worktree's branch but its head commit differs from the worktree's HEAD
- **THEN** the worktree is kept with `kept <path>: ...` and nothing is deleted

#### Scenario: No PR
- **WHEN** a clean worktree has no merged PR, whether it has an open PR, a closed-unmerged PR or none
- **THEN** it is kept, even when it has no commits beyond the default branch

#### Scenario: Dry run
- **WHEN** `--dry-run` is given and a worktree is a candidate
- **THEN** `would remove <path>` is printed, the worktree and its branch remain, and the summary counts it as would remove

#### Scenario: GitHub failure
- **WHEN** `gh` is missing or the merged-PR listing fails
- **THEN** it exits 1 with `safe-worktree-remove: ...` and removes nothing
