Archive order: archive `feat-38-parallel-ci-tests` before `fix-54-macos-ci-on-mini`; the fix-54 delta modifies the requirement feat-38 modifies.

## 1. Tests first

- [x] 1.1 `tests/ci_workflow_test.sh`: the `runs-on` expression, evaluated for push, same-repo PR, fork PR and unreadable head repository on both entries; the two job names; no other job names a self-hosted label; every `sudo` step is hosted-only (fails on main: no explicit name, no guard)

## 2. Workflow

- [x] 2.1 `.github/workflows/ci.yml`: explicit job name, `runs-on` expression with the fork guard
- [x] 2.2 Spotlight step hosted only; self-hosted steps for `TMPDIR` (per-job directory, removed last), npm and uv caches; drive cache key; `JOBS` for the Mini

## 3. Detached runs on macOS

- [x] 3.1 `tests/team_mechanic_test.sh`, `tests/team_security_test.sh`: a fake macOS `nohup` on `PATH` and a launcher that fails with `Operation not permitted` (failed before the change: the 4 and 2 detached checks of the Mini run, plus the launcher-failure cases)
- [x] 3.2 `bin/team-lib.sh` `team_spawn_detached`; `bin/team-security` and `bin/team-mechanic` use it and exit 1 with the reason when it fails
- [x] 3.3 `tests/isolation_lib.sh` prints `failed <suite>: FAIL ...` lines (case in `tests/run_all_test.sh` failed first); `tests/team_security_test.sh` prints `detached.out` when the run never finishes

## 4. Docs

- [x] 4.1 `docs/config.md`, `docs/operations.md`, `docs/scripts.md`, `openspec/config.yaml`
- [x] 4.2 `changelog.d/fix-54.md`, `TODO.md`, `PLAN.md` current state

## 5. Proof

- [x] 5.1 `openspec validate fix-54-macos-ci-on-mini --strict` and `--all --strict`, `./tests/run-all.sh` on WSL
- [x] 5.2 `gh pr checks` shows `test (ubuntu-latest)` and `test (macos-latest)`; the macOS job's `runner_name` is `mini-1` and its duration is compared with the 12-13 minute hosted baseline
