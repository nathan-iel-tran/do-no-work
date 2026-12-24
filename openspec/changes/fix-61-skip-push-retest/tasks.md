## 1. Tests first

- [x] 1.1 `tests/ci_push_dedupe_test.sh`: fake `gh`; skip only on a green same-SHA merge group run; every other case (no run, red, skipped, missing job, other SHA, other event, in-progress with named jobs green, API error, bad JSON, wrong usage) (fails before the script exists)
- [x] 1.2 `tests/ci_workflow_test.sh`: `dedupe` job shape, the `test` job's `if` evaluated for every event and `skip` value, required names match, `public-safety`, `windows` and `gitleaks` do not depend on it (fails on main)
- [x] 1.3 Tests for the cases a review found: empty or whitespace API bodies, no `jq`, no temp directory, stacked merge groups (only the pushed SHA's run counts), a missing, partial, lookalike or unreadable drive cache on `main` (including an earlier push run that was cancelled before saving it), `dedupe`'s timeout, the cache keys and hashed file matching the `test` job's cache key, argument errors

## 2. Script and workflow

- [x] 2.1 `scripts/ci-push-dedupe.sh`
- [x] 2.2 `.github/workflows/ci.yml`: `dedupe` job, `needs` and `if` on `test`
- [x] 2.3 MODIFIED deltas for the `changelog-fragments` and `pr-tooling` requirements that name the push run's test and changelog steps

## 3. Docs

- [x] 3.1 `docs/config.md` CI card, `docs/operations.md` (What CI runs, merge queue), `docs/scripts.md` card, `docs/REFERENCE.md` row
- [x] 3.2 `changelog.d/fix-61.md`

## 4. Proof

- [x] 4.1 The script against the real API for the SHAs of #144, #146 and #134 (skip=true) and for SHAs with no merge group run, a red merge group and a bad repo (skip=false)
- [x] 4.2 Probe on a scratch branch (deleted after): the skipped run concluded `success`, its test jobs are one `skipped` check named `test (${{ matrix.os }})`, and the other jobs ran
- [x] 4.3 `bash tests/ci_push_dedupe_test.sh`, `bash tests/ci_workflow_test.sh`, `./tests/run-all.sh`, public-safety, changelog check, `actionlint`, `openspec validate fix-61-skip-push-retest --strict` and `--all --strict`
