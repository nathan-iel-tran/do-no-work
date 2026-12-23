## 1. Tests first
- [x] 1.1 `tests/claude_review_inputs_test.sh`: `changed-files.txt` is fenced and lists every changed path, including docs, changelog and a rename
- [x] 1.2 `tests/claude_review_prompt_test.sh`: prompt names the checklist, includes prose, requires every file shown first

## 2. Code
- [x] 2.1 `scripts/claude-review-inputs.sh` writes `changed-files.txt`
- [x] 2.2 `.github/workflows/claude-review.yml` first-pass prompt

## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/config.md`, `changelog.d/fix-58.md`
