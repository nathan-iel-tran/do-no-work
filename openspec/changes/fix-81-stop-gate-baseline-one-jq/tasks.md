## 1. Tests first
- [x] 1.1 `tests/research_hooks_test.sh`: `--baseline` starts `jq` once
- [x] 1.2 `tests/research_hooks_test.sh`: a session id with spaces (inner, leading, trailing), slashes and dots, and a cwd ending in a space, name the same baseline in the PreToolUse and Stop calls
## 2. Code
- [x] 2.1 `claude/hooks/stop-gate.sh`: one `jq` read in `--baseline` mode
## 3. Docs
- [x] 3.1 `changelog.d/fix-81.md`
