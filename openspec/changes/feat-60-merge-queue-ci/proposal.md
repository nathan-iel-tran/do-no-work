## Why

feat-60, from the 23 Dec 2026 audit of PRs #99 to #131:

- The `protect-main` ruleset requires branches to be up to date. In 13 of 16 PRs someone merged main back into the branch, 29 times in total, and each merge reran CI and forced a fresh review. GitHub's merge queue removes that: the queue builds the merge commit itself and runs the required checks on it, so a branch never needs a main merge.
- #130 took three Mini runs to find bugs that only appear with no controlling terminal (`nohup` failing under launchd) or an unusual `TMPDIR`. The hosted Ubuntu leg ran with whatever the runner gave it, so it could not show either class.

## What Changes

- `ci.yml` also triggers on `merge_group` (type `checks_requested`). Every required check reports for it: `test (ubuntu-latest)`, `test (macos-latest)`, `gitleaks` and `public-safety` are jobs of `ci.yml`, so one trigger covers them.
- On `merge_group` the macOS leg stays on hosted `macos-latest`: the `runs-on` expression is unchanged and a merge group is neither a push nor a pull request, so the Mini is not chosen. The Mini's job-started hook allows only a push to `main` and a same-repository pull request of `ci.yml`, and would refuse the job.
- `public-safety` takes the checker script from the merge group's base SHA (`github.event.merge_group.base_sha`), not from the merge commit that contains the PR, so a PR cannot weaken the check that gates it.
- On Linux a separate `Tests without a terminal` step replaces the `Tests` step (which now runs on other OSes only) and runs `tests/run-all.sh` under `setsid -w`, stdin from `/dev/null`, with `TMPDIR` set to a trailing-slash path through a symlink. `setsid` leaves the job without a controlling terminal; a suite that assumes a terminal, or a plain temp path, fails on Ubuntu instead of on the Mini.
- `tests/ci_workflow_test.sh` evaluates the real `runs-on` expression for `merge_group` (macOS hosted, Ubuntu hosted), asserts the trigger, that all four required checks are jobs of `ci.yml`, that `public-safety` reads its base from the merge group, and that the Linux Tests step has the no-terminal wrapper and the odd `TMPDIR`.
- `docs/operations.md` (CI section): the exact owner steps to turn on the merge queue, including `pr-wait-merged` after `gh pr merge`.
- `bin/repo-bootstrap` keeps an existing `merge_queue` rule when it rewrites `protect-main` (it already writes "require up to date" off), tested with a fake `gh`.
- `bin/pr-wait-merged <owner/repo> <n>` (new, tested with a fake `gh`) waits for the merge through GraphQL `state` and `isInMergeQueue`. A PR the queue ejects stays OPEN (it does not become CLOSED), so exit 1 covers closed and dequeued-but-open, exit 2 covers errors and a 60 minute timeout (the queue's check timeout). `docs/operations.md` and the autobuild skill call it. Both installers copy `bin/*`, so no installer change.

## Owner steps (the ruleset is not changed by this PR)

Merge this PR first, so `ci.yml` answers `merge_group` events, then in Settings, Rules, `protect-main`:

1. Turn on "Require merge queue". Merge method: squash. Build concurrency 1, minimum group size 1, maximum group size 1 to start (one PR per group keeps a failure attributable), "Only merge non-failing pull requests", status check timeout 60 minutes.
2. Turn off "Require branches to be up to date before merging". The queue tests each PR on top of the current main plus the PRs ahead of it, so the rule is redundant, and keeping it forces the main merges the queue exists to remove.
3. Required status checks, exactly these four: `test (ubuntu-latest)`, `test (macos-latest)`, `gitleaks`, `public-safety`. Do not require `windows`, `pr-size`, `comment-check` or `pr-template`: the last three run on `pull_request` only and would never report for a merge group, so the queue would wait on them until it timed out. `windows` reports for a merge group but is not required today.
4. Keep the `REVIEWED` label gate where it is (it is a pull request check, evaluated before a PR enters the queue).

## Non-goals

- No change to the runner routing for `push` or `pull_request`, to the `user.type == 'User'` check, or to the ruleset itself.
- No workflow other than `ci.yml` gets a `merge_group` trigger.

## Impact

- Until the owner turns on the queue, `merge_group` never fires and CI behaves as before, except that Linux tests now run under the wrapper.
