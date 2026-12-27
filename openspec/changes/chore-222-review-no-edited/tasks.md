## 1. Review gate
- [x] 1.1 `tests/claude_review_workflow_test.sh`: this repo's caller has no `edited` and keeps opened, synchronize, reopened, ready_for_review (red before the change)
- [x] 1.2 `.github/workflows/review.yml`: drop `edited`

## 2. Docs and gates
- [x] 2.1 `changelog.d/chore-222.md`
- [x] 2.2 `openspec validate chore-222-review-no-edited --strict` clean; `tests/run-all.sh --only 'claude_review*'`
