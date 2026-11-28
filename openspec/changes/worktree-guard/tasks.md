## 1. Tests first
- [x] 1.1 `tests/worktree_guard_test.sh`: edit branches (primary tracked, untracked, worktree, allowlisted, outside root, missing file)
- [x] 1.2 `tests/worktree_guard_test.sh`: bash branches (dirty vs clean, each mutating subcommand, read-only git, `-C`, heredoc text)
- [x] 1.3 `tests/worktree_guard_test.sh`: agent branches (current, behind, off branch, offline, no isolation, worktree cwd)
- [x] 1.4 `tests/hooks_test.sh`: settings example wiring
## 2. Code
- [x] 2.1 `claude/hooks/worktree-guard.sh`
- [x] 2.2 `claude/settings.example.json`
## 3. Docs
- [x] 3.1 `docs/hooks.md`, `docs/REFERENCE.md`, `docs/config.md`
- [x] 3.2 `changelog.d/feat-21.md`
