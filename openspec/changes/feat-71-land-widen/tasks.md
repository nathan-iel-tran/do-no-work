## 1. Tests first
- [x] 1.1 `tests/land_test.sh`: one pass and one fail case per path class (guard incl. a test under `claude/hooks/`, `human_floor`, test, sensitive incl. an `owner_only` test that now lands and `.envrc`, lockfile incl. under a test directory, workflow and `.github/actions`, allow, other); `land.sh classify` output; bad `audit_checks` shape refuses
- [x] 1.2 `tests/land_test.sh`: lockfile audit through faked `commits/<sha>/check-runs`: named run from `github-actions` is READY; no `audit_checks`, another app, another name, skipped, failed, unfinished, read failure and commit-status-only are OWNER-MERGE
- [x] 1.3 `tests/claude_review_policy_test.sh`: a policy with `land_allow` and `owner_only` loads and the merged policy drops them; a non-array `land_allow` is rejected

## 2. Code
- [x] 2.1 `claude/skills/land/land.sh`: path classes, lockfile audit, `classify` subcommand, new policy keys
- [x] 2.2 `scripts/claude-review-lib/policy-merge.jq`: accept and drop the land keys
- [x] 2.3 `claude/skills/land/SKILL.md`: owner-merge classes; keep the evals under `claude/skills/land/evals/` true

## 3. Docs
- [x] 3.1 `docs/skills.md` (land card), `docs/config.md`
- [x] 3.2 `changelog.d/feat-71.md`
