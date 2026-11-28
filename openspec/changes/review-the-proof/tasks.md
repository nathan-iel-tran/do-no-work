## 1. Tests first
- [x] 1.1 `tests/claude_review_prompt_test.sh`: the workflow prompt carries the PR body, the proof rules, the cross-check, the comment rule and the BLOCK instruction
- [x] 1.2 `tests/claude_review_verdict_test.sh`: a BLOCK for a failed proof check posts the comment and keeps `REVIEWED` off
## 2. Code
- [x] 2.1 `.github/workflows/claude-review.yml` prompt
## 3. Docs
- [x] 3.1 `docs/config.md` claude-review card
- [x] 3.2 `changelog.d` fragment
