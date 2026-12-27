## 1. PR (a): authority split (chore-223)
- [x] 1.1 Failing tests: sourcing `team-lib.sh` defines the moved functions and constants from `team-authority.sh`; `team-lib.sh` defines none of them; `land.sh classify` says `guard` for `bin/team-authority.sh`; the mechanic refuses to write it; `dnw-apply` alerts on it; the deny-rule tests read the constants from the new file
- [x] 1.2 Move the App token code, `team_protection_missing`, `DENY_RULES` and `_TEAM_HARD_DENY` into `bin/team-authority.sh` unchanged; source it from `team-lib.sh`
- [x] 1.3 `land.sh` guard list, `dnw-apply` alert list, `_TEAM_MECHANIC_PROTECTED_FILES`
- [x] 1.4 Docs (`docs/scripts.md`, `docs/REFERENCE.md`), `changelog.d/chore-223.md`

## 2. PR (b): judge, policy, baseline, drift (feat-174)
- [ ] 2.1 Failing tests for the extractor, the verdict script, the policy ids, the workflow shape (trigger, permissions, trusted tools ref, model only from `vars`, no PR title/body/commits in the judge directory, no `statuses: write` in any workflow that runs PR code)
- [ ] 2.2 `.github/security-judge/policy.json`, `judge.md`, `baseline.json` (generated from main by the extractor)
- [ ] 2.3 `scripts/security-surface.sh`, `scripts/security-judge-verdict.sh`, `scripts/security-judge-drift.sh`
- [ ] 2.4 `.github/workflows/security-judge.yml`, `.github/workflows/security-drift.yml`
- [ ] 2.5 Docs (`docs/config.md`, `docs/operations.md`, `docs/REFERENCE.md`), `changelog.d/feat-174.md`

## 3. PR (c): floor and tiers in land and the policy (feat-175 or next free)
- [ ] 3.1 Failing tests in `tests/land_test.sh` for each tier scenario in the spec, and in `tests/claude_review_policy_test.sh` for the new keys
- [ ] 3.2 `review-policy.json`: floor paths in `owner_only`, new `engine_auto` and `engine_permission`; `policy-merge.jq` accepts them
- [ ] 3.3 `land.sh`: floor class, engine tiers, judge status read, DM in `after`; drop the engine scripts from the hard-coded guard list
- [ ] 3.4 `claude/skills/land/SKILL.md`, `docs/skills.md`, `docs/config.md`, `changelog.d/<id>.md`

## 4. Proof
- [ ] 4.1 Each PR: targeted suites, `openspec validate --all --strict`, round-1 Opus full-diff review, Sonnet deltas, fresh Opus final-head PASS
