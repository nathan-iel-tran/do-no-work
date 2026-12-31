## 1. Tests first
- [x] 1.1 `tests/ci_wait_test.sh`: default capped to 270, explicit large value capped, 270 and lower untouched, `CI_WAIT_BACKGROUND=1` keeps the long timeout, capped run exits 1 and never 0, invalid `CI_WAIT_BACKGROUND`
- [x] 1.2 `tests/hooks_test.sh`: the PR-created context names `ci-wait`, not `--watch`
## 2. Code
- [x] 2.1 `bin/ci-wait`
- [x] 2.2 `claude/hooks/post-pr-create.sh`
## 3. Text
- [x] 3.1 `claude/agents/implementer.md`, `claude/skills/autobuild/SKILL.md`, `claude/skills/tighten/HOOK-INSTALL.md`
- [x] 3.2 `docs/scripts.md`, `docs/hooks.md`
- [x] 3.3 `changelog.d/fix-145.md`
