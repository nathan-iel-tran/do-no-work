## 1. Tests first
- [x] 1.1 `tests/claude_review_show_test.sh`: the wrapper prints the diff, one file's diff, the diffstat and the log; refuses `--output`, `--no-index`, `/proc`, home files, parent traversal, unchanged files, revisions, options, unknown modes and bad refs; runs git without a token or config that runs code
- [x] 1.2 `tests/help_flags_test.sh` covers `claude-review-show.sh --help`
## 2. Code
- [x] 2.1 `scripts/claude-review-show.sh`
## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/fix-32.md`
