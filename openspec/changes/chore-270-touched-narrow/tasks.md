## 1. Tests first
- [x] 1.1 `tests/ci_plan_test.sh`: helpers, fixtures, `suite-seconds*.txt` and workflows other than `ci.yml` go to `ci-touched-suites.sh`; the runner, isolation files, CI scripts and `ci.yml` stay full
- [x] 1.2 `tests/ci_touched_suites_test.sh`: helper, fixture, `suite-seconds` and `scripts/review-eval` mapping, and every case that stays full

## 2. Scripts
- [x] 2.1 `scripts/ci-plan.sh`
- [x] 2.2 `scripts/ci-touched-suites.sh`

## 3. Docs
- [x] 3.1 `docs/scripts.md`, `docs/operations.md`, `docs/config.md`
- [x] 3.2 `changelog.d/chore-270.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_plan_test.sh`, `bash tests/ci_touched_suites_test.sh`, `openspec validate --all --strict`
- [x] 4.2 Replay of 162 runs: full plans before and after, and the three Mac-only failures still selected
