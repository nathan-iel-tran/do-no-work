## 1. Policy
- [x] 1.1 Test first: `owner_only` and `owner_only_branches` load, bad types fail closed, tiers unchanged (`tests/claude_review_policy_test.sh`)
- [x] 1.2 Accept both keys in `scripts/claude-review-lib/policy-merge.jq`; add the lists to `.github/review-policy.json`

## 2. Gate
- [x] 2.1 Tests first: PR 161 files allowed, PR 160 (workflow) asked, label add on owner-only asked, CI-labelled owner-only merge allowed, mechanic branches asked, unreadable lists ask (`tests/hooks_test.sh`)
- [x] 2.2 Enforce in `claude/hooks/gate-self-merge.sh`

## 3. Docs
- [x] 3.1 `docs/hooks.md` card, `docs/config.md`, `changelog.d/fix-70.md`
