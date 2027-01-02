## 1. Tests first
- [x] 1.1 `tests/land_compose_test.sh`: the #278 shape is auto; every threat case, rename, add, remove, parse failure, missing PyYAML, fetch failure and no merge base stay hold; comment-only and reorder are auto
- [x] 1.2 `tests/land_tiers_test.sh`: openspec markdown with a guard or gate name is auto; non-markdown and credential names keep their tier
- [x] 1.3 `tests/land_detector_test.sh`, `tests/workflow_diff_test.sh`: step-level env auto, skip-style keys, gate steps, secrets and job-level env

## 2. Code
- [x] 2.1 `claude/skills/land/compose_diff.py`: parsed-YAML timing-only comparison
- [x] 2.2 `land.sh`: narrow only the two compose hold patterns through the helper
- [x] 2.3 `land.sh`: openspec markdown skips the veto names
- [x] 2.4 `workflow_diff.py`: step-level env rule

## 3. Docs
- [x] 3.1 `claude/skills/land/SKILL.md`, `docs/skills.md`; the land evals cover outcomes, not tiers, so no eval case
- [x] 3.2 `changelog.d/feat-207.md`
