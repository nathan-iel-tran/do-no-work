## 1. Tests
- [x] 1.1 `tests/ci_workflow_test.sh`: ubuntu rows are 4 of 4, a `static` job runs the tree-wide checks, the shards do not, the aggregator needs and reads both (fails on main)

## 2. Workflow
- [x] 2.1 `.github/workflows/ci.yml`: ubuntu-latest parts 1 to 4 of 4
- [x] 2.2 `.github/workflows/ci.yml`: `static` job; `test (<os>)` needs it
- [x] 2.3 `.github/workflows/ci.yml`: macOS part 1 keeps the `bash -n` step, on the macOS bash

## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/operations.md`: part count and static job
- [x] 3.2 `changelog.d/chore-218.md`

## 4. Checks
- [x] 4.1 `./tests/run-all.sh --check-parts 4`, `bash tests/ci_workflow_test.sh`, `openspec validate chore-218-ubuntu-four-parts-static-once --strict`
