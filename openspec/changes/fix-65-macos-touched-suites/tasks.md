## 1. Tests first

- [x] 1.1 `tests/run_all_test.sh`: `--only` with a comma list runs the matching suites and no others; `--only` that matches nothing exits 2 with `no suite matches` (fails on main)
- [x] 1.2 `tests/ci_touched_suites_test.sh`: shared file, unknown file, a suite's own file, a file a suite names, a file one script away, a file two scripts away or named only by data or a sourced script, a sourced library, docs only, odd file names, empty input, a covered suite, a deleted suite, another workflow, hook modules and skills with their own unit tests, a `git grep` that fails, sorted output without repeats, `portability_test.sh` always listed, and the real tree (fails before the script exists)
- [x] 1.3 `tests/ci_workflow_test.sh`: the pick-suites step's `if` evaluated for every event and matrix entry, exactly one step reads `github.event_name`, the `Tests` step passes `--only` only from `SUITES` as one argument and the Linux step never does, checkout depth 2, the pick-suites step run against a real merge commit (and failing on a checkout that is not one, on a failing diff and on a failing script), its place between the checkout and `Tests`, the `test` job's `if` reads neither `matrix` nor the event, check names unchanged (fails on main)

## 2. Script, runner and workflow

- [x] 2.1 `tests/run-all.sh`: comma list for `--only`, exit 2 when nothing matches
- [x] 2.2 `scripts/ci-touched-suites.sh`
- [x] 2.3 `.github/workflows/ci.yml`: `fetch-depth: 2`, the pick-suites step, the `Tests` step

## 3. Docs

- [x] 3.1 `docs/operations.md` (What CI runs, touched suites, running tests), `docs/config.md` CI card, `docs/scripts.md` card, `docs/REFERENCE.md` row
- [x] 3.2 `changelog.d/fix-65.md`

## 4. Proof

- [x] 4.1 The script over the files of the last 40 merged pull requests: 25 run `full` (team-lib 13, ci.yml 7, runner 2, installer 1, hook module 1, skill 1), the macOS suite seconds fall to 0.755 of a full run on that mix and to about a third on the 15 that narrow
- [x] 4.2 Mutation probe: break each of five sample files (`bin/pr-size`, `scripts/claude-review-collect.sh`, `claude/agents/eng.md`, `claude/rules.d/warn-git-stash.md`, `examples/team/config.json`), run the full suite, and every suite that fails is in the script's list for that file (0 missed)
- [x] 4.3 Real pull request runs: this PR (shared files, so full: macOS 8m21s) and a probe PR on top of it with a small code change (10 suites: macOS 2m33s), both check names on both, against the 8.4 min baseline
- [x] 4.4 `bash tests/ci_touched_suites_test.sh`, `bash tests/ci_workflow_test.sh`, `bash tests/run_all_test.sh`, `./tests/run-all.sh`, public-safety, changelog check, `actionlint`, `openspec validate fix-65-macos-touched-suites --strict` and `--all --strict`
