## 1. Sweep
Files: `tests/safe_worktree_remove_test.sh`, `bin/safe-worktree-remove`.
- [x] 1.1 Tests: single-path regression, merged and matching head, head differs, open or no PR, detached, dirty, in use, deleted directory pruned, dry run, `gh` failure, run from a linked worktree, main checkout never a candidate, summary counts
- [x] 1.2 Factor the refusals into one function; implement `--sweep`, `--dry-run`, `--help`

## 2. Docs and checks
- [x] 2.1 `docs/scripts.md`, `tests/help_flags_test.sh`, changelog fragment
- [x] 2.2 `openspec validate --all --strict`, targeted suites, `pr-size local`
