## 1. Tests
- [x] 1.1 `tests/pr_wait_settled_test.sh`: green, red, timeout, no checks, several PRs, failed fetch, usage, the gh hint
- [x] 1.2 Card suites: `tests/implementer_agent_test.sh`, `tests/agent_card_fixes_test.sh`, `tests/investigator_agent_test.sh`

## 2. Code
- [x] 2.1 `bin/pr-wait-settled`
- [x] 2.2 `claude/agents/implementer.md` (end at push, fix run), `claude/agents/investigator.md`, `claude/skills/autobuild/SKILL.md`

## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/REFERENCE.md`, `docs/skills.md`
- [x] 3.2 `changelog.d/feat-180.md`

## 4. Proof
- [x] 4.1 Independent review to PASS; targeted suites; `openspec validate feat-180-builders-end-at-push --strict`; `pr-size local`
