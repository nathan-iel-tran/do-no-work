## 1. Tests first
- [x] 1.1 `tests/claude_review_sandbox_test.sh`: the workflow allows only the wrapper under `dontAsk`, denies `Read`, `Grep` and `Glob` under `/proc` and `.git`, scopes the file tools to the workspace, removes PR-committed settings after both checkouts, scrubs the origin token with a trusted hook, loads tools from `main` only, and has no probe, debug or ungated step
## 2. Code
- [x] 2.1 `.github/workflows/claude-review.yml`: wrapper-only Bash rule, `dontAsk`, `--setting-sources user`, deny rules, settings removal step, `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA`, trusted `settings`, prompt
## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/operations.md` (live-replay checklist and pin record), `docs/scripts.md`, `changelog.d/fix-33.md`
