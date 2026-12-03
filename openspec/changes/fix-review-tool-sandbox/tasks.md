## 1. Tests first
- [x] 1.1 `tests/claude_review_sandbox_test.sh`: the wrapper refuses `--output`, `--no-index`, `/proc`, home files, parent traversal, unchanged files, revisions, options and bad refs; runs git without a token or config that runs code; the workflow allows only the wrapper, `dontAsk`, and denies `Read` under `/proc` and `.git`
## 2. Code
- [x] 2.1 `scripts/claude-review-show.sh`
- [x] 2.2 `.github/workflows/claude-review.yml`: wrapper-only Bash rule, `dontAsk`, deny rules, `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA`, prompt
## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/scripts.md`, `docs/REFERENCE.md`, `docs/operations.md`, `changelog.d/fix-32.md`
