## 1. Reviewer binding
- [x] 1.1 `tests/land_test.sh`, `tests/review_pass_test.sh`: accepted with a reviewer-card id on the exact head; refused for wrong head, short sha, delta scope, BLOCK, missing or unknown id, non-reviewer agentType, text not matching the transcript (red before the change)
- [x] 1.2 `claude/skills/land/land.sh`: `--reviewer <id>` check; printed `review-pass` line carries the id
- [x] 1.3 `bin/review-pass`: same check

## 2. Routing-only red
- [x] 2.1 `tests/land_test.sh`: routing-only red accepted under a full PASS, refused without one or with a real finding (red before the change)
- [x] 2.2 `claude/skills/land/land.sh`: routing-only exemption

## 3. Skills and bookkeeping
- [x] 3.1 `claude/skills/land/SKILL.md`, `claude/skills/autobuild/SKILL.md`: the builder's final full PASS is the merge verdict
- [x] 3.2 `changelog.d/feat-185.md`
- [x] 3.3 `openspec validate feat-185-single-pass-verdict --strict` clean; `tests/run-all.sh --only 'land*,review_pass*'`
