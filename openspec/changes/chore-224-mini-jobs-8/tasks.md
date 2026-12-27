## 1. Tests
- [x] 1.1 `tests/ci_workflow_test.sh`: the Mini runs 8 suites at once; JOBS x parts stays within 1.6 times the Mini's 10 cores (fails on main)

## 2. Workflow
- [x] 2.1 `.github/workflows/ci.yml`: self-hosted JOBS 8

## 3. Docs
- [x] 3.1 `changelog.d/chore-224.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_workflow_test.sh`, `openspec validate chore-224-mini-jobs-8 --strict`
