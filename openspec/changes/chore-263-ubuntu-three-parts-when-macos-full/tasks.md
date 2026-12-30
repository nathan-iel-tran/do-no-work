## 1. Tests
- [x] 1.1 `tests/ci_plan_test.sh`: Ubuntu rows are 3 of 3 with the full macOS rows, 4 of 4 otherwise
- [x] 1.2 `tests/ci_workflow_test.sh`: the `static` job runs `--check-parts 3` and `--check-parts 4` separately

## 2. Code
- [x] 2.1 `scripts/ci-plan.sh`: pick the Ubuntu rows from the macOS rows
- [x] 2.2 `.github/workflows/ci.yml`: `static` runs `--check-parts 3`

## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/scripts.md`, `docs/operations.md`: the 3-or-4 rule
- [x] 3.2 `changelog.d/chore-263.md`

## 4. Checks
- [x] 4.1 `openspec validate chore-263-ubuntu-three-parts-when-macos-full --strict`
