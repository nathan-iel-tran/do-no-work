## 1. Measure
- [ ] 1.1 Baseline from main run 50719573708: per-suite macOS seconds, job 21m21s
- [ ] 1.2 Linux CPU seconds (user + sys) per suite, and spawn counts per call site from bash xtrace for the heaviest suites

## 2. Do not run suites twice
Files: `tests/run-all.sh`, `tests/test_isolation_test.sh`, `tests/isolation-suites.sh`, `tests/run_all_test.sh`.
- [ ] 2.1 `tests/isolation-suites.sh` prints the suites run under a fresh `HOME`; `test_isolation_test.sh` reads it
- [ ] 2.2 `run-all.sh` reports those suites as `covered` when the isolation suite is selected; test in `run_all_test.sh`

## 3. Fewer spawns
- [ ] 3.1 `bin/team-lib.sh`: derive the config repo once per process
- [ ] 3.2 Heaviest suites: cut repeated fixture and fake spawns, keeping every check name and assertion

## 4. Proof
- [ ] 4.1 Every touched suite keeps its check count (sorted `ok` lines diff empty against main)
- [ ] 4.2 `JOBS=3 ./tests/run-all.sh` passes repeatedly; macOS job under 15 minutes in CI
- [ ] 4.3 Changelog fragment, `openspec validate fix-47-macos-suite-time --strict` and `--all --strict`
