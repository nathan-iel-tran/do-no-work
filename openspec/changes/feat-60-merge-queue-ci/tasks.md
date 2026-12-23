## 1. Tests first

- [ ] 1.1 `tests/ci_workflow_test.sh`: `merge_group` trigger; `runs-on` for `merge_group` on both entries; the four required checks are jobs of `ci.yml`; `public-safety` reads its base from the merge group; Linux Tests step runs under `setsid -w` with stdin `/dev/null` and a symlinked, trailing-slash `TMPDIR` (fails on main)

## 2. Workflow

- [ ] 2.1 `.github/workflows/ci.yml`: `merge_group` trigger, public-safety base, Linux wrapper

## 3. Proof

- [ ] 3.1 Scratch branch: revert `team_spawn_detached` and run the affected suites under the wrapper; keep the output for the PR
- [ ] 3.2 Full suite under the wrapper on Linux; fix any latent bug it shows

## 4. Docs

- [ ] 4.1 `docs/operations.md` CI section: merge queue owner steps
- [ ] 4.2 `changelog.d/feat-60.md`, `TODO.md`, `PLAN.md` current state
