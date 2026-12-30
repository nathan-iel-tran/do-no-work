## 1. Tests first
- [x] 1.1 `tests/reviewer_agent_test.sh`: sticky grades section, grade kept at every severity, repo-wide sweep
- [x] 1.2 `tests/implementer_agent_test.sh`: declared-untested list with `none` form, fix scope from round 2, byte-for-byte verdict files, `Prior findings` file holds Notes and the Open list
- [x] 1.3 `tests/land_test.sh`: the final-head reviewer gets Notes and the Open list as read-only inputs

## 2. Cards and skills
- [x] 2.1 `claude/agents/reviewer.md`
- [x] 2.2 `claude/agents/implementer.md`
- [x] 2.3 `claude/skills/land/SKILL.md`

## 3. Docs and gates
- [x] 3.1 `docs/skills.md`, `changelog.d/feat-193.md`
- [x] 3.2 `openspec validate feat-193-review-sticky-grades --strict` clean; `tests/run-all.sh --only '*agent*'`, `tests/land_test.sh`, `tests/docs_links_test.sh`
