## 1. Tests
- [x] 1.1 `tests/ci_plan_test.sh`: every pull request rule, merge group, push, a failing `ci-touched-suites.sh`, and the workflow `plan` step against a real merge commit (fails on main)

## 2. Script and workflow
- [x] 2.1 `scripts/ci-plan.sh`
- [x] 2.2 `.github/workflows/ci.yml`: `plan` job; `shard` needs it, takes the matrix and `SUITES` from it; the scope step is removed
- [x] 2.3 `tests/ci_workflow_test.sh`: matrix rows come from a push plan; assertions of the removed step move to `ci_plan_test.sh`

## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/REFERENCE.md`: one entry for `ci-plan.sh`
- [x] 3.2 `changelog.d/chore-226.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_plan_test.sh`, `bash tests/ci_workflow_test.sh`, `./tests/run-all.sh --check-parts 4`, `openspec validate chore-226-ci-plan-macos-scope --strict`
