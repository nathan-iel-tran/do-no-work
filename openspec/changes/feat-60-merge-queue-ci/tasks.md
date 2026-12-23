## 1. Tests first

- [x] 1.1 `tests/ci_workflow_test.sh`: `merge_group` trigger; `runs-on` for `merge_group` on both entries; the four required checks are jobs of `ci.yml`; `public-safety` reads its base from the merge group; Linux Tests step runs under `setsid -w` with stdin `/dev/null` and a symlinked, trailing-slash `TMPDIR` (fails on main)

## 2. Workflow

- [x] 2.1 `.github/workflows/ci.yml`: `merge_group` trigger, public-safety base, Linux wrapper

- [x] 2.2 `claude/skills/tighten/tests/preflight_test.sh` compared a logical path with git's resolved one; it now uses `pwd -P` (the one latent bug the symlinked `TMPDIR` showed; only Linux runs this suite)
- [x] 2.3 `tests/bootstrap_test.sh` then `bin/repo-bootstrap`: an existing `merge_queue` rule survives a rerun
- [x] 2.4 After #132 merges: merge origin/main and make `claude/skills/autobuild/SKILL.md` sections 4 and 5 wait for MERGED after `gh pr merge`
- [x] 2.5 `tests/pr_wait_merged_test.sh` then `bin/pr-wait-merged`; `docs/operations.md`, autobuild `SKILL.md`, `docs/scripts.md`, `docs/REFERENCE.md` call or list it (review: a dequeued PR stays OPEN, it is not CLOSED)

## 3. Proof

- [x] 3.1 Scratch branch: revert `team_spawn_detached` and run the affected suites under the wrapper; keep the output for the PR
- [x] 3.2 Full suite under the wrapper on Linux; fix any latent bug it shows

## 4. Docs

- [x] 4.1 `docs/operations.md` CI section: merge queue owner steps
- [x] 4.2 `changelog.d/feat-60.md`, `TODO.md`, `PLAN.md` current state

## 5. Open (not fixed here)

- 14 suites fail when `TMPDIR` contains a space (`team_knowledge`, `escape_host_pass`, `worktree_guard`, `team_mechanic` under `test_isolation*`, `claude_review_ledger`, `review_eval_run`, `run_all`, `team_gate_sandbox`, `team_git_guard`, `team_proof_gate`, `team_schedule*`); the Ubuntu wrapper uses a symlinked trailing-slash `TMPDIR` until they are fixed.
