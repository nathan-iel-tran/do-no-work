## 1. PR (a): authority split (chore-223)
- [x] 1.1 Failing tests: sourcing `team-lib.sh` defines the moved functions and constants from `team-authority.sh`; `team-lib.sh` defines none of them; `land.sh classify` says `guard` for `bin/team-authority.sh`; the mechanic refuses to write it; `dnw-apply` alerts on it; the deny-rule tests read the constants from the new file
- [x] 1.2 Move the App token code, `team_protection_missing`, `DENY_RULES` and `_TEAM_HARD_DENY` into `bin/team-authority.sh` unchanged; source it from `team-lib.sh`
- [x] 1.3 `land.sh` guard list, `dnw-apply` alert list, `_TEAM_MECHANIC_PROTECTED_FILES`
- [x] 1.4 Docs (`docs/scripts.md`, `docs/REFERENCE.md`), `changelog.d/chore-223.md`

## 2. PR (b1): surface, policy, baseline, drift (feat-174)
- [x] 2.1 Failing tests for the extractor (each set, widened vs changed, pinned digests, missing name errors, never executes the tree), the policy ids and keys, the drift threshold, and the drift workflow shape
- [x] 2.2 `.github/security-judge/policy.json`, `baseline.json` generated from the default branch by the extractor
- [x] 2.3 `scripts/security-surface.sh`, `scripts/security-judge-drift.sh`
- [x] 2.4 `.github/workflows/security-drift.yml` (push to the default branch and weekly; issue plus one DM line)
- [x] 2.5 Docs, `changelog.d/feat-175.md`

## 3. PR (b2): judge, verdict, canaries (next free feat id)
- [ ] 3.1 Failing tests for the verdict script (schema, stale sha, model variable, status text) and the workflow shapes (triggers, per-job permissions, trusted tools ref, no repo checkout in the judge job, model only from `vars`, no PR title, body or commits, no `statuses: write` in any workflow that runs PR code)
- [ ] 3.2 `.github/security-judge/judge.md`, `canaries/*`, the fixture render of effective permissions
- [ ] 3.3 `scripts/security-judge-verdict.sh`, `.github/workflows/security-judge.yml`, `.github/workflows/security-judge-verdict.yml`, the canary step in `security-drift.yml`
- [ ] 3.4 Docs, changelog fragment

## 4. PR (c): floor and tiers in land and the policy (next free feat id)
- [ ] 4.1 Failing tests in `tests/land_test.sh` for each tier scenario, and in `tests/claude_review_policy_test.sh` for the new keys
- [ ] 4.2 `review-policy.json`: floor paths in `owner_only`, `engine_auto`, `engine_permission`, `engine_authors`; `policy-merge.jq` accepts them
- [ ] 4.3 `land.sh`: floor and instruction-file rules, authorship gate, canary issue check, judge status read, veto window, DM in `after`; drop the engine scripts from the hard-coded guard list
- [ ] 4.4 `claude/skills/land/SKILL.md` (also names `bin/team-authority.sh`), `claude/agents/mechanic.md` guard-file list, `docs/skills.md`, `docs/config.md`, changelog fragment

## 5. Proof
- [ ] 5.1 Each PR: targeted suites, `openspec validate --all --strict`, round-1 Opus full-diff review, Sonnet deltas, fresh Opus final-head PASS
