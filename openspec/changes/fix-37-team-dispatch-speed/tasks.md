## 1. Measure
- [x] 1.1 Record the baseline: 682 checks, wall time, per-section time

## 2. Split and speed up
Files: `tests/team_dispatch_*.sh`.
- [x] 2.1 Move the fakes, helpers and `new_env` into `tests/team_dispatch_fixture.sh`; build the seed remote once and copy it per case
- [x] 2.2 Split the sections into six suites; check names and the sorted `ok` lines diff empty against main's single suite (675 each), 682 checks in total
- [x] 2.3 Run `JOBS=8 ./tests/run-all.sh` and the split suites in parallel repeatedly with no failure

## 3. Release
- [x] 3.1 `changelog.d/fix-37.md`; `SLOWEST_FIRST` in `tests/run-all.sh` lists the split suites
- [x] 3.2 `./tests/run-all.sh`, shellcheck, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, `tests/docs_links_test.sh`, `openspec validate fix-37-team-dispatch-speed --strict`, `openspec validate --all --strict`
