## 1. Tests first
- [x] 1.1 `tests/ci_workflow_test.sh`: push routes macOS to `macos-latest` (fails on main); shard timeout is 30

## 2. Workflow
- [x] 2.1 `.github/workflows/ci.yml`: `push` leaves the Mini condition of `runs-on`

## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/operations.md`
- [x] 3.2 `changelog.d/chore-269.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_workflow_test.sh`, `./tests/run-all.sh --only 'ci_*'`, `openspec validate --all --strict`
- [ ] 4.2 A real hosted full run on a temporary branch finishes inside 30 minutes
