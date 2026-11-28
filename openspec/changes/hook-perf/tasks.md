## 1. Tests first
- [x] 1.1 `tests/hooks_test.sh`: heredoc commit bodies in double-quoted `$(...)` (data, `$(...)` in body, shell-fed body, fake markers, arithmetic, trailing push) and a 100 KB commit body under 2 s with a trailing push denied
- [x] 1.3 `tests/block_secrets_test.sh`: each pattern, placeholders, nested fields, fail closed, no value in the reason
- [x] 1.4 `tests/hooks_test.sh`: wiring for `block-secrets` and the merge-TODO `if`; `tests/portability_test.sh` scans the settings example for `grep -P`
## 2. Code
- [x] 2.1 `autonomy-gate.sh` fast exit and `autonomy_gate.py`
- [x] 2.2 `push-guard.py` `verdict()`, `__main__` guard, heredoc in `$(...)` inside double quotes
- [x] 2.3 `openspec-autonomy.sh`
- [x] 2.4 `block-secrets.sh`
- [x] 2.6 `bin/dnw-apply` guard files
- [x] 2.7 `claude/settings.example.json`
## 3. Docs
- [x] 3.1 `docs/hooks.md` cards, `docs/REFERENCE.md` index, `docs/scripts.md` guard list
- [x] 3.2 `changelog.d` fragment
