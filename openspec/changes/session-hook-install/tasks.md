## 1. Tests first
- [x] 1.1 `tests/precommit_install_test.sh`: missing hook installs, nothing missing is silent, untrusted owner skipped, no pre-commit on PATH reported, `default_install_hook_types` honoured, worktree uses the common dir
- [x] 1.2 `tests/block_secrets_test.sh` and `tests/auto_ff_pull_test.sh`
- [x] 1.3 `tests/research_hooks_test.sh`: user-dirty tree untouched by the session skips, session-edited tree runs, no baseline runs
- [x] 1.4 `tests/hooks_test.sh`: post-pr-create with the real do-no-work workflow layout from a non-repo cwd, wiring checks
## 2. Code
- [x] 2.1 `claude/hooks/precommit-install.sh`
- [x] 2.2 `claude/hooks/block-secrets.sh`, `claude/hooks/auto-ff-pull.sh`
- [x] 2.3 `claude/hooks/stop-gate.sh`
- [x] 2.4 `claude/hooks/post-pr-create.sh`
- [x] 2.5 `claude/settings.example.json`
## 3. Docs
- [x] 3.1 `docs/hooks.md`, `docs/REFERENCE.md`
- [x] 3.2 `changelog.d` fragments
