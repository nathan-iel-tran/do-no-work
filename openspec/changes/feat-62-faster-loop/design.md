## Why `edited` decides

A rerun of a workflow run replays the original event payload, so `github.event.pull_request.body` is the old body. A new event reads the current body. `edited` in the caller's `pull_request.types` is a new event on every body edit. A repo that does not list it (apartment-watch) gets a fresh event only from `reopened` or `synchronize`. The hook and skill are used fleet-wide, so the rule names the condition instead of one remedy.

## Which suites go in the pre-push hook

Timed on WSL, one run each, serial, cold file cache not forced:

| Step | Seconds |
|---|---|
| portability_test | 0.9 |
| docs_links_test | 0.1 |
| help_flags_test | 0.3 |
| ci_workflow_test | 0.7 |
| review_pin_bump_test | 8.1 |
| changelog.sh check | 1.3 |
| shell syntax loop | measured with the script |

`review_pin_bump_test` is 8.1 of about 11 seconds. It runs entirely against a fake `gh` and a throwaway HOME, so it is not environment-dependent. It stays because it is the suite behind two red heads (#111) and the whole step runs in parallel, so it sets the wall time, not the sum. If measured wall time on a real push is over 15 seconds the suite is the one to drop. Dropped: nothing so far. `bootstrap_test`, `pr_size_test` and `team_lib_test` (the macOS-only reds) are not static and are not in the hook.

## Fail closed

A listed suite that does not exist is a failure, not a skip: a rename would otherwise silently shrink the check. The script clears `GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE`, which git sets for hooks, because suites build their own repos.

## Working checkout, not the pushed ref

The hook runs in the checkout, so it sees staged and untracked files and not the commit being pushed. Testing the ref would need a temporary checkout of it per push. That is left out; the docs state the limit.

## Why a rerun without `--failed`

In `claude-review.yml` the model runs in job `analyze` and coverage is scored in job `review` from its artifact. A coverage-only red is `analyze` green and `review` red, so `--failed` only re-scores the same findings. A plain `gh run rerun <review-run>` runs the model again, and also works for the older single-job layout.
