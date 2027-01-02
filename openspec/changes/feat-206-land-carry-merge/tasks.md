## 1. Tests first
- [ ] 1.1 `tests/land_carry_test.sh`: real temporary git repos; accept one and two clean merges; refuse each case in the card, each proven to fail with its check removed
- [ ] 1.2 `tests/review_pass_test.sh`: carried verdict posted with the carried note; a refused carry posts nothing
## 2. Code
- [ ] 2.1 `claude/skills/land/land.sh`: `carry_reason`, `load_tier`, note lines
- [ ] 2.2 `bin/review-pass`: call `land.sh chain` for a verdict for another head
## 3. Docs
- [ ] 3.1 `claude/skills/land/SKILL.md`, `docs/skills.md`, `docs/scripts.md`
- [ ] 3.2 `changelog.d/feat-206.md`
