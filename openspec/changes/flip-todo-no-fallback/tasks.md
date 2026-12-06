## 1. Tests first
- [x] 1.1 `tests/flip_todo_test.sh`: no PR number (empty stdin, non-merge command) flips nothing and never calls `gh pr list`
- [x] 1.2 `tests/flip_todo_test.sh`: `-R` to another repo flips nothing; `-R` to the cwd repo flips and passes `-R` to `gh`
- [x] 1.3 `tests/hooks_test.sh`: settings example pipes the hook JSON to the script
## 2. Code
- [x] 2.1 `claude/skills/backlog/flip-todo-on-merge.sh`
- [x] 2.2 `claude/settings.example.json`
## 3. Docs
- [x] 3.1 `claude/skills/backlog/hook-install.md`, `docs/hooks.md`
- [x] 3.2 `changelog.d/fix-34.md`
