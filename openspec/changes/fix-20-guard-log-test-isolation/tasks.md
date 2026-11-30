## 1. Tests first
- [x] 1.1 `tests/test_isolation_test.sh`: every suite referencing `claude/hooks` is discovered, passes and leaves a sentinel HOME without a guard log (fails on the old `block_secrets_test.sh`)
## 2. Code
- [x] 2.1 `tests/block_secrets_test.sh` and `tests/research_hooks_test.sh`: temp `CLAUDE_GUARD_LOG`
- [x] 2.2 `tests/run-all.sh`: export a temp `CLAUDE_GUARD_LOG` for the run
## 3. Docs
- [x] 3.1 `docs/operations.md`
- [x] 3.2 `changelog.d/fix-20.md`, `TODO.md`
