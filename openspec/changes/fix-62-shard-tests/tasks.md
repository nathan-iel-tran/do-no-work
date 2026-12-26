## 1. Tests first

- [x] 1.1 `tests/run_all_parts_test.sh`: union of the parts equals `--list` for 1 to 5 parts, each suite once, same split on every call, the recorded halves within 20%, an unlisted suite lands in a part, bad values exit 2, a dropped, doubled, unknown or empty part fails `--check-parts`, `--part` with `--only`, the skill suites in a part, a covered suite whose shards are in the other part (fails on main: no `--part`)
- [x] 1.2 `tests/ci_workflow_test.sh`: the shard matrix rows per OS are parts 1 to n of n, the aggregator `test (<os>)` needs `shard` and is hosted, the required names are unchanged, `JOBS` on the Mini is 5, every shard runs `--check-parts` before `--part`, the aggregator's script exits 0 only for a `success` shard result and the aggregator runs in a cancelled run (fails on main)

## 2. Implementation

- [x] 2.1 `tests/run-all.sh`: `--part`, `--check-parts`, `--list --part`
- [x] 2.2 `tests/suite-seconds.txt` from six green CI runs of 24 Dec
- [x] 2.3 `.github/workflows/ci.yml`: `shard` matrix job, aggregator `test (<os>)`

## 3. Measure on the Mini

- [x] 3.1 Unsharded and sharded timing runs on `mini-1` and `mini-2` with 1, 2 and 3 runs started together; decide whether the macOS leg ships in two parts (it does: 46 s faster alone, mean wall 8 to 15% lower under contention, makespan 0.6 to 12% higher)
- [x] 3.2 Not needed: the macOS leg ships in two parts; the one-part fallback and its cost are in the PR

## 4. Docs

- [x] 4.1 `docs/operations.md` (Testing, What CI runs), `docs/config.md` CI card
- [x] 4.2 `changelog.d/fix-62.md`

## 5. Checks

- [x] 5.1 `bash tests/run_all_parts_test.sh`, `bash tests/ci_workflow_test.sh`, `./tests/run-all.sh`, public-safety, changelog check, `actionlint`, `openspec validate fix-62-shard-tests --strict` and `--all --strict`
- [x] 5.2 The two parts run end to end locally (`--part 1/2`, `--part 2/2`) and their union of suites equals the full run

## 6. Merge main (26 Dec)

- [x] 6.1 `shard` takes `needs: dedupe` and its condition; `test (<os>)` needs `dedupe` and `shard` and is skipped on `skip=true` (tests in `tests/ci_workflow_test.sh`)
- [x] 6.2 macOS pull request shards pass the touched-suite list as `--only <list> --part <i>/2`; `run-all.sh` exits 0 with a note for a part that holds none of the listed suites and still exits 2 for a list that matches nothing (tests in `tests/run_all_parts_test.sh`)
- [x] 6.3 `run-all.sh` keeps main's host test slots and comma-separated `--only`; docs merged
