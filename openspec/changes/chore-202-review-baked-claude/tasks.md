## 1. Baked Claude Code lookup
- [x] 1.1 Tests first: `tests/claude_review_baked_claude_test.sh` (match, newer pin, missing binary, not linux-x64, unreadable action source, manifest unreachable, manifest without linux-x64, checksum mismatch)
- [x] 1.2 `scripts/claude-review-baked-claude.sh`
- [x] 1.3 `claude-review.yml`: analyze and second-analyze run it and pass `path_to_claude_code_executable`; workflow test checks the action directory SHA equals the `uses:` SHA
- [x] 1.4 `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/chore-202.md`
- [x] 1.5 `./tests/run-all.sh --only 'claude_review_*'`, `openspec validate --all --strict`
