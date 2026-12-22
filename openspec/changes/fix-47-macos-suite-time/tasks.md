## 1. Measure
- [x] 1.1 Baseline from main run 50719573708: per-suite macOS seconds, job 21m21s
- [x] 1.2 Linux CPU seconds (user + sys) per suite, and spawn counts per call site from bash xtrace and PATH shims for the heaviest suites

## 2. Do not run suites twice
Files: `tests/run-all.sh`, `tests/test_isolation_test.sh`, `tests/test_isolation_2_test.sh`, `tests/test_isolation_3_test.sh`, `tests/isolation_lib.sh`, `tests/isolation-suites.sh`, `tests/run_all_test.sh`.
- [x] 2.1 `tests/isolation-suites.sh` prints the suites run under a fresh `HOME` and deals them to three shards; the shards read it
- [x] 2.2 `run-all.sh` reports those suites as `covered` when every shard is selected; tests in `run_all_test.sh` (covered row, not run twice, `--only` still runs them, shards partition the list)

- [x] 2.3 Shards pass the caller's npm cache to the suites and print a note for every skip line, so `stop_typecheck_test.sh` still runs its real-tsc checks; test in `run_all_test.sh`

## 3. Fewer spawns
- [x] 3.1 `bin/team-lib.sh`, `bin/team-dispatch`: skip the roles check for empty `roles`, create the state directory only when missing, read the lock pid with `read`, plain-input fast paths for `lc` and `clean`, one `jq` in `trusted_actor`
- [x] 3.2 Team fixtures and fakes: one seed repository per suite, subshell-free fake `gh`, glob-based poll helpers, keeping every check name and assertion; the fixtures' cleanup waits for engineer runners before removing the temp tree (a race the faster ticks exposed in `team_dispatch_question_test.sh`)

## 4. Use the idle time
- [x] 4.1 `ci.yml`: stop Spotlight indexing and `JOBS=4` for the macOS entry of the test matrix, docs in `docs/config.md`

## 5. Proof
- [x] 5.1 Every touched suite keeps its check count (sorted `ok` lines diff empty against main)
- [ ] 5.2 macOS job under 15 minutes in CI
- [ ] 5.3 Changelog fragment, `openspec validate fix-47-macos-suite-time --strict` and `--all --strict`
