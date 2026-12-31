## Why

Merge groups waited a median 4.7 minutes for the Mac in the last 7 days, and a burst of groups queues behind each other on the two Mini runners, because every merge group runs the full macOS suite set (about 10 minutes) even when its pull requests touched one script. The pull request run of each queued PR already ran the suites it touches on macOS.

- A merge group's macOS leg can run only the suites its whole diff against the base touches, the same decision a pull request gets. The estimate is 4 to 6 minutes instead of about 10.
- The push to `main` straight after runs the full macOS set, so a Mac-only failure outside the affected suites still shows on `main` within minutes.
- The full run happens once per burst of merges: a push run that has not finished is cancelled by the next push to `main`. The workflow-level group `ci-${{ github.ref }}` with `cancel-in-progress: true` already does this for the whole run (the Linux and other jobs of the older push run included, as today), so no concurrency line changes; tests now pin it.
- Doubt means full: anything the mapping cannot place, a missing base or an empty or failed diff, and any change to a CI script or workflow, keep the full macOS plan.

## What Changes

- `scripts/ci-plan.sh`: `merge_group` takes the base sha as its second argument, diffs it against `HEAD` (fetching it when the shallow checkout lacks it) and plans like a pull request over that diff. A missing or malformed base, a failed fetch, a failed or empty diff, and a failing or empty `scripts/ci-touched-suites.sh` give the full plan instead of failing. `push` stays full.
- `scripts/ci-touched-suites.sh`: a `HOOK-INSTALL.md` of the tighten skill and a `graders/*.md` file of the land skill's evals no longer force `full`; no Mac suite reads them. `tests/suite-seconds.Linux.txt` still forces `full`, because `run_all_test.sh` and `run_all_parts_test.sh` read it.
- `.github/workflows/ci.yml`: the `plan` step passes the merge group base sha; the push `dedupe` call also requires `shard (macos-latest 1/2)` and `shard (macos-latest 2/2)`, which only a full plan creates, so a scoped Mac pass in the merge group never lets the push skip its full run. The `if:` of every job and the names of the required checks are unchanged.
- `tests/ci_plan_test.sh`, `tests/ci_touched_suites_test.sh`, `tests/ci_push_dedupe_test.sh`, `tests/ci_workflow_test.sh`: new cases, including the concurrency shape and cancelled merge group and push runs in the dedupe.
- `docs/config.md`, `docs/operations.md`, `docs/scripts.md`, `docs/REFERENCE.md`: describe the merge group plan.

## Impact

Required checks `test (ubuntu-latest)` and `test (macos-latest)` keep their names and meaning; no gate job `if:` changes. The Linux job runs the full suite as before. A Mac-only failure outside the suites a group touches now shows on `main` minutes after the merge instead of before it. There is no alert on a red run on `main` beyond the failed run in Actions; this change adds none. A merge group that a pull request run already tested on the same tree is still skipped, and the push after it now runs the full Mac set because the skipped shards leave no full-scope record.

A failing full run on `main` may belong to any merge in the burst whose run was cancelled; to find which, list `git log <last green main sha>..<failed sha>` and run the failing suite at each (`./tests/run-all.sh --only <suite>`), or `git bisect`. Nothing reads the result of a push run on `main` (no alert, digest, `land.sh`, lander or deploy does; they read pull request status rollups and release workflows), so no alert, digest or merge step reacts to a cancelled run. On GitHub, though, the `test (<os>)` jobs run under `always()`, so on a cancelled push run they may still end red on that commit, with the run itself `cancelled` and the `shard` jobs `cancelled` rather than failed: that is how to tell it from a real failure. Making `test` skip on a cancelled push run needs a change to the `if:` of a gate job, which is the owner's call, so it is not part of this change. A real failure on `main` is as visible as before. A push after a scoped or tree-skipped merge group also runs the full Linux suite again, because the dedupe skips only when the whole group run was full. A stream of merges cannot starve the full run for ever: each cancelled run needs a newer push, pushes come from the serial merge queue (a group takes minutes and each merge is an owner action), and the newest push always runs to the end; no age limit is added.

Rollback: make the `merge_group` case of `ci-plan.sh` print the full plan again (`gh pr revert <PR>` does it).
