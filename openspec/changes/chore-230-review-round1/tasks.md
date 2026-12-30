## 1. Tests first
- [x] 1.1 `tests/reviewer_agent_test.sh`: the `## Checklist` items, the `Nothing else found.` line, the scope lock, the severity bar with nits under `Notes` and the untested-new-code rule (red before the card change)
- [x] 1.2 `tests/implementer_agent_test.sh`: the self-review against the reviewer checklist before the first push, every instance of a finding class, `Notes` under Open

## 2. Cards and skills
- [x] 2.1 `claude/agents/reviewer.md`
- [x] 2.2 `claude/agents/implementer.md`
- [x] 2.3 `claude/skills/autobuild/SKILL.md` and `claude/skills/land/SKILL.md`: final-head reviewer may get `Prior findings`

## 2b. Prior findings
- [x] 2b.1 Tests first in `tests/reviewer_agent_test.sh`, `tests/implementer_agent_test.sh`, `tests/land_test.sh`: a `Prior findings` field (`none` included) locks scope, the implementer keeps a findings file and names it in the hand-back, land and autobuild pass its content
- [x] 2b.2 `reviewer.md`, `implementer.md`, `land` and `autobuild` skills say the same

## 2c. Untested new code blocks
- [x] 2c.1 Tests first in `tests/reviewer_agent_test.sh`, `tests/land_test.sh`, `tests/implementer_agent_test.sh`: a scope-locked review blocks on new code with an error path or new behaviour and no test
- [x] 2c.2 `reviewer.md`, `implementer.md`, `land` and `autobuild` skills, `docs/skills.md` and the spec deltas say the same

## 3. Docs and gates
- [x] 3.1 `docs/skills.md`, `changelog.d/chore-230.md`
- [x] 3.2 `openspec validate chore-230-review-round1 --strict` clean; `tests/run-all.sh --only '*review*'`, `--only '*agent*'`, `--only 'land*'`
