## 1. Tests first
- [x] 1.1 `tests/land_test.sh`: a delta verdict on the current head is refused, a verdict with no scope line is refused, a full verdict is ready; the skill prose checks carried over from PR 179
- [x] 1.2 `tests/review_pass_test.sh`: same three cases, nothing posted on refusal; the card asks for the scope line
- [x] 1.3 `tests/hooks_test.sh`: the post-pr-create reminder names the scope line
## 2. Code
- [x] 2.1 `claude/agents/reviewer.md`
- [x] 2.2 `claude/skills/land/land.sh`, `bin/review-pass`
- [x] 2.3 `claude/skills/land/SKILL.md`, `claude/hooks/post-pr-create.sh`, `claude/agents/implementer.md`
## 3. Docs
- [x] 3.1 `docs/skills.md`, `docs/scripts.md`, `docs/operations.md`, `docs/hooks.md`
- [x] 3.2 `changelog.d/fix-74.md`
