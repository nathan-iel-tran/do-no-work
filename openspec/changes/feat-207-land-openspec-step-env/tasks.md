## 1. Tests first
- [x] 1.1 `tests/land_tiers_test.sh`: openspec markdown with a guard or gate name is auto; non-markdown, credential names, `owner_only` and `human_floor` keep their tier
- [x] 1.2 `tests/land_chain_test.sh`: a delta link touching openspec markdown is accepted; a non-markdown guard file or a secrets name is refused
- [x] 1.3 `tests/land_detector_test.sh`, `tests/workflow_diff_test.sh`: step-level env auto; skip-style keys, gated and Claude style actions, secrets, `GH_TOKEN`, job and workflow env, and a removed step with an env

## 2. Code
- [x] 2.1 `land.sh`: openspec markdown skips the veto names
- [x] 2.2 `workflow_diff.py`: step-level env rule

## 3. Docs
- [x] 3.1 `claude/skills/land/SKILL.md`, `docs/skills.md`
- [x] 3.2 `changelog.d/feat-207.md`
