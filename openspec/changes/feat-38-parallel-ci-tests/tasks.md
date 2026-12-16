## 1. Runner

- [x] 1.1 Write `tests/run_all_test.sh` with fake suites: parallel faster than serial sum, failure exit code and log printed, `JOBS=1` works, `--only`, timeout note
- [x] 1.2 Parallelise `tests/run-all.sh` (`JOBS`, `SUITE_DIR`, per-suite log and result files, ordered summary, failed logs after it)
- [x] 1.3 Run the full suite with `JOBS=1` and the default; fix any suite that shares state (mktemp, not serialising)

## 2. CI

- [x] 2.1 `ci.yml`: ubuntu-latest on pull requests, ubuntu-latest and macos-latest on push to main
- [x] 2.2 Check `tests/ci_discovery_test.sh` and rulesets for references to the macOS check

## 3. Docs

- [x] 3.1 `docs/operations.md`, `docs/config.md`, `CLAUDE.md`: document `JOBS` and the CI matrix
- [x] 3.2 Changelog fragment, TODO item removed
- [x] 3.3 `openspec validate feat-37-parallel-ci-tests --strict` and `openspec validate --all --strict`
