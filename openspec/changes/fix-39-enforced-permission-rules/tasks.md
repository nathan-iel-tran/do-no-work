## 1. Tests first
- [x] 1.1 `tests/hooks_test.sh`: no unenforced `Write`/`Glob`/`Grep` path rule or mixed-wildcard `Bash` rule in the example, the checker flags the past instances, the Gmail send denies exist
## 2. Code
- [x] 2.1 `claude/settings.example.json`: drop the `Write(...)` rules, add the Gmail send denies
## 3. Docs
- [x] 3.1 `docs/config.md`
- [x] 3.2 `changelog.d/fix-39.md`
