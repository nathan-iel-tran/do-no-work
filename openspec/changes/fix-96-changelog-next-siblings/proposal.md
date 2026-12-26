## Why
`scripts/changelog.sh next` reads only `CHANGELOG.md` and `changelog.d/` of the checkout it runs in, so builders working in parallel worktrees get the same ID. On main on 26 Dec 2026 `./scripts/changelog.sh next fix` printed `fix-81` while fix-81, fix-84 and fix-93 were already open PRs. Three real collisions in 38 PRs since 24 Dec (two PRs both titled fix-74, two fix-63, two chore-202, one of which was renumbered to chore-205 in an extra commit); each cost a renumber commit, a CI run and a review round. Orchestrators now hand-pick IDs in briefs to dodge it.

## What Changes
- `next <type>` takes the highest number for the type over: `CHANGELOG.md` and the fragments of this checkout (as today); the fragments in `changelog.d/` of every other worktree of the same repository, committed or not (worktree paths that no longer exist are skipped); and IDs that start a branch name, for local branches and `origin` remote-tracking branches.
- Outside a git repository, or in a repository with no other worktrees and no such branches, the answer is unchanged.
- No network call, no fetch. One `git worktree list` and one `git for-each-ref`.
- A git command that fails inside a repository is a failure, not a silent fallback.

## Impact
- Specs: `changelog-fragments` (Next free ID).
- Code: `scripts/changelog.sh`, `tests/changelog_test.sh`, `changelog.d/fix-96.md`, docs that describe `next`.
- Known limit: two builders that both call `next` before either creates a branch or a fragment still collide. Cutting the branch `<id>-<slug>` right after `next` closes the window. No lock.
