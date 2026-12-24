## 1. Tests first
- [x] 1.1 `tests/ci_workflow_test.sh`: merge group on macOS routes to the Mini (fails on main), Ubuntu stays hosted, other events unchanged, no step of `test` reads `github.event_name`, `JOBS` on the Mini is 6

## 2. Workflow
- [x] 2.1 `.github/workflows/ci.yml`: `merge_group` in the macOS routing expression

## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/operations.md`: routing, accepted risk, install the hook first
- [x] 3.2 Correct the contradicting sentence in `feat-60-merge-queue-ci`'s delta
- [x] 3.3 `changelog.d/fix-60.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_workflow_test.sh`, `./tests/run-all.sh --only 'ci_*'`, public-safety, changelog check, `openspec validate fix-60-merge-group-mini --strict` and `--all --strict`
- [x] 4.2 PR states it must not enter the queue before the Mini's hook is installed; no merge, no labels
