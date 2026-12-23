## 1. Tests first

- [x] 1.1 `tests/ci_workflow_test.sh`: `merge_group` trigger; `runs-on` for `merge_group` on both entries; the four required checks are jobs of `ci.yml`; `public-safety` reads its base from the merge group; Linux Tests step runs under `setsid -w` with stdin `/dev/null` and a symlinked, trailing-slash `TMPDIR` (fails on main)

## 2. Workflow

- [x] 2.1 `.github/workflows/ci.yml`: `merge_group` trigger, public-safety base, Linux wrapper

- [x] 2.3 `tests/bootstrap_test.sh` then `bin/repo-bootstrap`: an existing `merge_queue` rule survives a rerun
- [ ] 2.4 After #132 merges: merge origin/main and make `claude/skills/autobuild/SKILL.md` sections 4 and 5 wait for MERGED after `gh pr merge`

## 3. Proof

- [x] 3.1 Scratch branch: revert `team_spawn_detached` and run the affected suites under the wrapper; keep the output for the PR
- [x] 3.2 Full suite under the wrapper on Linux; fix any latent bug it shows

## 4. Docs

- [x] 4.1 `docs/operations.md` CI section: merge queue owner steps
- [x] 4.2 `changelog.d/feat-60.md`, `TODO.md`, `PLAN.md` current state
- [x] 2.2 `claude/skills/tighten/tests/preflight_test.sh` compared a logical path with git's resolved one; it now uses `pwd -P` (the one latent bug the symlinked `TMPDIR` showed; only Linux runs this suite)
