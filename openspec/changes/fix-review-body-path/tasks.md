## 1. Tests first
- [x] 1.1 `tests/claude_review_prompt_test.sh`: the step's output path equals the prompt's path and sits under the workspace, not `runner.temp`
## 2. Code
- [x] 2.1 `.github/workflows/claude-review.yml`: write the body to `.claude-review-input/pr-body.md`, point the prompt at it
## 3. Docs
- [x] 3.1 `changelog.d/fix-24.md`
