## 1. Tests first
- [ ] 1.1 `tests/land_test.sh`: one pass and one fail case per path class (guard incl. a test under `claude/hooks/`, `human_floor`, test, sensitive incl. an `owner_only` test that now lands, lockfile with and without a successful audit check, `audit_checks` named and default regex, allow, other); `land.sh classify` output; bad `audit_checks` shape refuses
- [ ] 1.2 `tests/land_test.sh`: workflow cases through `land.sh check` with faked `gh` (patch, compare, contents): a cache-step-only diff is READY; diffs touching `permissions:`, `secrets.`, `runs-on`, `pull_request_target` and an unpinned `uses:` are OWNER-MERGE; renamed and removed workflows are OWNER-MERGE; a new workflow is checked as all added lines; missing patch, unreadable base, unreadable head, compare failure and missing `python3` are OWNER-MERGE
- [ ] 1.3 `tests/land_workflow_check_test.sh`: the checker alone, one pass and one fail per rule in design.md (status, patch integrity, YAML subset items, ancestors incl. same-indent sequence under `runs-on:`, each protected token, matrix with expression `runs-on`, split and built expressions, non-ASCII, each `uses:` rule incl. third-party re-pin pass and new third-party fail, first-party via `first_party_owners`), plus the adversarial set: anchor and alias, merge key, block scalar hiding a key, `${{ secrets[format(...)] }}`, `toJSON(secrets)`, indentation moving a line under `permissions:`, flow mapping `{uses: ...}`, local reusable workflow, quoted `"permissions"` key with a `\u` escape
- [ ] 1.4 `tests/claude_review_policy_test.sh`: a policy with `land_allow` and `owner_only` loads and the merged policy drops them; a non-array `land_allow` is rejected

## 2. Code
- [ ] 2.1 `claude/skills/land/workflow-check.py` (standard library only)
- [ ] 2.2 `claude/skills/land/land.sh`: path classes, lockfile audit, workflow inputs and fail-closed handling, `classify` subcommand, new policy keys
- [ ] 2.3 `scripts/claude-review-lib/policy-merge.jq`: accept and drop the land keys
- [ ] 2.4 `claude/skills/land/SKILL.md`: owner-merge classes, reviewer brief for workflow PRs; keep the evals under `claude/skills/land/evals/` true

## 3. Docs
- [ ] 3.1 `docs/skills.md` (land card), `docs/config.md` if it documents `review-policy.json` keys
- [ ] 3.2 `changelog.d/feat-71.md`
