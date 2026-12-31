## 1. Tests
- [x] 1.1 `tests/ci_plan_test.sh`: one PR and several PRs in a group, unknown path, CI script change, rename, deletion, empty diff, missing base, failed diff, push always full
- [x] 1.2 `tests/ci_touched_suites_test.sh`: `HOOK-INSTALL.md` and a grader `.md` do not force full; `suite-seconds.Linux.txt` still does
- [x] 1.3 `tests/ci_push_dedupe_test.sh`: a scoped Mac pass in the merge group is not a full one
- [x] 1.4 `tests/ci_workflow_test.sh`: the plan step passes the base sha, the push dedupe names the two full shards
- [x] 1.5 `tests/ci_workflow_test.sh`, `tests/ci_push_dedupe_test.sh`: the concurrency shape and cancelled runs

## 2. Code
- [x] 2.1 `scripts/ci-plan.sh`: `merge_group <base>`
- [x] 2.2 `scripts/ci-touched-suites.sh`: the two inert files
- [x] 2.3 `.github/workflows/ci.yml`: plan step and push dedupe names

## 3. Docs
- [x] 3.1 `docs/config.md`, `docs/operations.md`, `docs/scripts.md`, `docs/REFERENCE.md`
- [x] 3.2 `changelog.d/feat-203.md`

## 4. Checks
- [x] 4.1 `openspec validate feat-203-mac-scoped-merge-group --strict`
- [x] 4.2 Replay of the plan step over recent merge groups in the PR's Proof, with total Mac suite seconds per merge
