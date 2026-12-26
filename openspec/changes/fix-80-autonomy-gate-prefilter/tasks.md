## 1. Tests first
- [x] 1.1 `tests/hooks_test.sh`: python3 is not started for commands that only name `claude` inside other paths; it still starts for `.claude`, `claude/hooks`, `autonomy-level`, `.CLAUDE` and quote-split `.cla""ude`
- [x] 1.2 `tests/hooks_test.sh`: quote-split and `cd`-relative tamper writes still ask or deny
## 2. Code
- [x] 2.1 `claude/hooks/autonomy-gate.sh`: pre-filter keyword `claude` becomes `\.claude|claude/hooks`
## 3. Docs
- [x] 3.1 `docs/hooks.md`
- [x] 3.2 `changelog.d/fix-80.md`
