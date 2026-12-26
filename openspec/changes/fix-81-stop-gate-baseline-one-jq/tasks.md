## 1. Tests first
- [x] 1.1 `tests/research_hooks_test.sh`: `--baseline` starts `jq` once
- [x] 1.2 `tests/research_hooks_test.sh`: a session id with spaces (inner, leading, trailing), slashes and dots, and a cwd ending in a space, name the same baseline in the PreToolUse and Stop calls
- [x] 1.3 `tests/research_hooks_test.sh`: baseline and Stop agree for a newline inside the session id, cwd or file path, a trailing newline in cwd, numeric and object file_path, string tool_input, tabs, unicode, NUL, numeric, empty and missing session id, missing and empty cwd
## 2. Code
- [x] 2.1 `claude/hooks/stop-gate.sh`: one NUL-separated `jq` read in `--baseline` mode, old reads as the fallback for other shapes
## 3. Docs
- [x] 3.1 `changelog.d/fix-81.md`
