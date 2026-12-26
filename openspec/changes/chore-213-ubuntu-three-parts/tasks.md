## 1. Tests
- [x] 1.1 `tests/ci_workflow_test.sh`: ubuntu rows are 3 of 3, macOS rows stay 2 of 2 (fails on main)

## 2. Workflow
- [x] 2.1 `.github/workflows/ci.yml`: ubuntu-latest parts 1 to 3 of 3

## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/operations.md`: per-OS part count
- [x] 3.2 `changelog.d/chore-213.md`

## 4. Checks
- [x] 4.1 `./tests/run-all.sh --check-parts 3`, `bash tests/ci_workflow_test.sh`, the touched suites, `openspec validate chore-213-ubuntu-three-parts --strict` and `--all --strict`
