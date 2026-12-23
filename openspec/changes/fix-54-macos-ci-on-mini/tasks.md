Archive order: archive `feat-38-parallel-ci-tests` before `fix-54-macos-ci-on-mini`; the fix-54 delta modifies the requirement feat-38 modifies.

## 1. Tests first

- [x] 1.1 `tests/ci_workflow_test.sh`: the `runs-on` expression, evaluated for push, same-repo PR, fork PR and unreadable head repository on both entries; the two job names; no other job names a self-hosted label; every `sudo` step is hosted-only (fails on main: no explicit name, no guard)

## 2. Workflow

- [x] 2.1 `.github/workflows/ci.yml`: explicit job name, `runs-on` expression with the fork guard
- [x] 2.2 Spotlight step hosted only; self-hosted steps for `TMPDIR` (per-job directory, removed last), npm and uv caches; drive cache key; `JOBS` for the Mini

## 3. Docs

- [x] 3.1 `docs/config.md`, `docs/operations.md`, `openspec/config.yaml`
- [x] 3.2 `changelog.d/fix-54.md`, `TODO.md`, `PLAN.md` current state

## 4. Proof

- [ ] 4.1 `openspec validate fix-54-macos-ci-on-mini --strict` and `--all --strict`, `./tests/run-all.sh` on WSL
- [ ] 4.2 `gh pr checks` shows `test (ubuntu-latest)` and `test (macos-latest)`; the macOS job's `runner_name` is `mini-1` and its duration is compared with the 12-13 minute hosted baseline
