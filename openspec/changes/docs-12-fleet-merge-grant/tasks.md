## 1. Hook message
- [x] 1.1 Tests first: no-CI context names reviewer, `--match-head-commit`, separate calls, never red/pending/BLOCKed, and no longer says "to the user"; CI context's needs-human line points at the independent-review path
- [x] 1.2 Update the three messages in `claude/hooks/post-pr-create.sh`
- [x] 1.3 `docs/hooks.md` entry, `changelog.d/docs-12.md`
- [x] 1.4 `bash tests/hooks_test.sh`, `openspec validate --all --strict`
