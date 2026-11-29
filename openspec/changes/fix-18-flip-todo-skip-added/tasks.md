## 1. Tests first
- [x] 1.1 `tests/flip_todo_test.sh`: added line stays open, pre-existing line flips, diff failure flips nothing and exits 0, already-ticked untouched, dry-run writes nothing, stdin PR detection
## 2. Code
- [x] 2.1 `claude/skills/backlog/flip-todo-on-merge.sh`: skip PR-added lines, portable ID extraction, jq
## 3. Docs
- [x] 3.1 `docs/hooks.md`, `claude/skills/backlog/hook-install.md`
- [x] 3.2 `changelog.d/fix-18.md`
