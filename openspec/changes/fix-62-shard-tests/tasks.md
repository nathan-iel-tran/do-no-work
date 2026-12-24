## 1. Tests first

- [ ] 1.1 `tests/run_all_parts_test.sh`: union of the parts equals `--list` for 1 to 5 parts, each suite once, same split on every call, the recorded halves within 20%, an unlisted suite lands in a part, bad values exit 2, a name with a space fails `--check-parts`, `--part` with `--only` (fails on main: no `--part`)
- [ ] 1.2 `tests/ci_workflow_test.sh`: the shard matrix rows per OS are parts 1 to n of n, the aggregator `test (<os>)` needs `shard` and is hosted, the required names are unchanged, `JOBS` on the Mini is 5, every shard runs `--check-parts` before `--part` (fails on main)

## 2. Implementation

- [ ] 2.1 `tests/run-all.sh`: `--part`, `--check-parts`, `--list --part`
- [ ] 2.2 `tests/suite-seconds.txt` from six green CI runs of 24 Dec
- [ ] 2.3 `.github/workflows/ci.yml`: `shard` matrix job, aggregator `test (<os>)`

## 3. Measure on the Mini

- [ ] 3.1 Unsharded and sharded timing runs on `mini-1` and `mini-2`, alone and with a second run in flight; decide whether the macOS leg ships in two parts
- [ ] 3.2 If it does not save time, ship the macOS leg as one part and say why in the PR

## 4. Docs

- [ ] 4.1 `docs/operations.md` (Testing, What CI runs), `docs/config.md` CI card
- [ ] 4.2 `changelog.d/fix-62.md`

## 5. Checks

- [ ] 5.1 `bash tests/run_all_parts_test.sh`, `bash tests/ci_workflow_test.sh`, `./tests/run-all.sh`, public-safety, changelog check, `actionlint`, `openspec validate fix-62-shard-tests --strict` and `--all --strict`
- [ ] 5.2 The two parts run end to end locally (`--part 1/2`, `--part 2/2`) and their union of suites equals the full run
