Archive order: archive `fix-18-flip-todo-skip-added` and `flip-todo-no-fallback` before `fix-52-flip-todo-followups`; its deltas MODIFY requirements those two changes add.

## 1. Tests first

- [x] 1.1 `tests/flip_todo_test.sh`: with a merged `[feat-48]` PR, `feat-48 follow-up:`, `feat-48 follow-ups (...)` and `feat-48 evidence:` lines stay open, a mid-line `(feat-48 ...)` mention stays open, and only the real `feat-48` line flips (fails on main)
- [x] 1.2 `tests/flip_todo_test.sh`: the fix-18 "added by the PR" fixture leads with the ID, so only the added-line skip keeps it open (fails with that skip removed)

## 2. Code

- [x] 2.1 `claude/skills/backlog/flip-todo-on-merge.sh`: match the ID as the leading tag, skip `follow-up`/`follow-ups`/`evidence`, report the skip count

## 3. Docs

- [x] 3.1 `docs/hooks.md`, `claude/skills/backlog/hook-install.md`
- [x] 3.2 `changelog.d/fix-52.md`
- [x] 3.3 `TODO.md`: handoff follow-ups
