## 1. Tests first
- [x] 1.1 `tests/claude_review_inputs_test.sh`: fenced files, random fence, forged end fence, commit range, symlinks at the input paths and directory, leftover files, missing inputs
- [x] 1.2 `tests/claude_review_collect_test.sh`: redaction of token shapes and private key blocks, valid JSON kept, facts from the execution file, no raw log, missing and unparseable execution files, symlinked output directory
- [x] 1.3 `tests/claude_review_show_test.sh` and `tests/help_flags_test.sh` cover the refactored wrapper and `--help` of both new scripts
## 2. Code
- [x] 2.1 `scripts/claude-review-lib/git.sh`, `ledger.sh`, `exec-log.jq`, `diff-parse.jq`, `redact.jq`
- [x] 2.2 `scripts/claude-review-inputs.sh`, `scripts/claude-review-collect.sh`
- [x] 2.3 `scripts/claude-review-show.sh` on `cr_git_isolated`
## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-34.md`
