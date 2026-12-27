## 1. Review gate
- [x] 1.1 `tests/claude_review_workflow_test.sh`: this repo's caller keeps `edited` and gates the job on a base change or a non-edit event, with the fork guard (red before the change)
- [x] 1.2 `.github/workflows/review.yml`: add the `if:` gate

## 2. Docs and gates
- [x] 2.1 `changelog.d/chore-222.md`
- [x] 2.2 `openspec validate chore-222-review-no-edited --strict` clean; `tests/run-all.sh --only '*review*'`
