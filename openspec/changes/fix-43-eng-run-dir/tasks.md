## 1. Tests first

- [x] 1.1 Update the fake `claude` in `tests/team_dispatch_test.sh` to write result.json and HANDOFF.md under the io dir
- [x] 1.2 Add tests: argv carries `--add-dir` io, prompt and agent file never ask for a write under `.claude/`, io files exist, worktree stays clean
- [x] 1.3 Update `tests/team_hooks_test.sh` for the marker in `DNW_TEAM_IO`

## 2. Code

- [x] 2.1 `bin/team-dispatch`: io dir helper, issue/answer/settings/result/handoff/review-input paths, `--add-dir`, `DNW_TEAM_IO`
- [x] 2.2 `claude/agents/eng.md`: paths from the prompt, no `.claude/` writes
- [x] 2.3 `claude/hooks/team-context-budget.sh`: marker and message use `DNW_TEAM_IO`

## 3. Docs

- [x] 3.1 `docs/team.md`, `docs/scripts.md`, `docs/hooks.md`
- [x] 3.2 changelog.d/fix-43.md, TODO (feat-48 evidence)
- [x] 3.3 `openspec validate fix-43-eng-run-dir --strict`
