## 1. Tests
- [x] 1.1 `tests/ci_tree_dedupe_test.sh`: record only when full; lookup hit, miss, expired, fork run, run of an older head sha, wrong event, red job, API failure; usage errors
- [x] 1.2 `tests/ci_workflow_test.sh`: dedupe runs on merge_group, a tree-matched merge group still reports both test checks, the artifact is recorded only on pull requests

## 2. Script and workflow
- [x] 2.1 `scripts/ci-tree-dedupe.sh` with `record` and `lookup`
- [x] 2.2 `.github/workflows/ci.yml`: `dedupe` on merge_group, `test` aggregator and recording

## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/config.md`, `changelog.d/chore-227.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_tree_dedupe_test.sh`, `bash tests/ci_workflow_test.sh`, `bash tests/ci_push_dedupe_test.sh`, `openspec validate chore-227-merge-group-tree-skip --strict`
