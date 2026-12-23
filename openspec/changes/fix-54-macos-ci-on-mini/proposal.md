## Why

fix-54: the `test (macos-latest)` check is a required status check and GitHub's shared macOS arm64 pool is at capacity. On 22 Dec 2026 every macOS job from about 09:55 UTC queued 15 minutes and was cancelled with 0 steps ("Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times"). A required check that cannot start blocks every PR.

The owner's Mac Mini now runs a self-hosted runner for this repo: `mini-1`, labels `self-hosted, macOS, ARM64, mini`, registered at repo level, run as an unprivileged `ci` user (no sudo, cannot write `/opt/homebrew`) behind a pf fence that keeps it off the owner's loopback services. The host provides `git jq gh perl python3 shellcheck gitleaks gtimeout` from `/opt/homebrew`. The Mini is an M4 with 10 cores (4 performance, 6 efficiency); GitHub's `macos-latest` has 3.

## What Changes

- `.github/workflows/ci.yml`, `test` job: the macOS entry of the matrix is routed to `[self-hosted, macOS, ARM64, mini]` for pushes to `main` and for pull requests that are opened by a user (not a bot) from a branch of this repository. A pull request from a fork, a Dependabot pull request (same repository, but a bot's unreviewed action bumps), any other bot's pull request and any case where the head repository or the author cannot be read keep `macos-latest` (hosted): the self-hosted label is chosen only on a positive match. The Ubuntu entry is unchanged.
- The job gets an explicit `name: test (${{ matrix.os }})`, so the two required checks, `test (ubuntu-latest)` and `test (macos-latest)`, keep their names whatever the matrix or `runs-on` becomes.
- The Spotlight step (`sudo mdutil -a -i off`) runs on GitHub-hosted runners only. On the Mini `ci` has no sudo, and with sudo it would turn indexing off for the owner's whole machine.
- A step on self-hosted runners gives the job its own `TMPDIR`, a fresh directory in the runner user's per-user temp directory (where a hosted runner's `TMPDIR` already lives), removed by a last `always()` step, and points the npm and uv caches into `RUNNER_TEMP`, which the runner's job-completed hook empties. A hosted VM is thrown away and the Mini is not, so a job must leave no temp files or package caches for the next one. `TMPDIR` is not put in `RUNNER_TEMP` because that is under `/Users/ci`, and `team-security` refuses a scratch directory under a home path (the first run on the Mini failed `team_security_test.sh` and a `team_mechanic` check in `test_isolation_2_test.sh` for that reason). The runner's tool cache (`setup-node` and `setup-uv` downloads) stays, as it is meant to.
- The drive runtime cache key includes `runner.environment` and `runner.arch`, so a runtime built on the Mini (macOS 26, M4) is never restored on a hosted runner, or the other way round.
- `JOBS` on the Mini is 6 (the hosted macOS entry keeps 4, Ubuntu keeps its default of the core count): the 10 cores are shared with the owner's other services, which keep a load average around 3.
- `tests/ci_workflow_test.sh` (new): evaluates the `runs-on` expression for push, same-repo PR by a user, Dependabot and other bot PRs, fork PR, unreadable head repository and unreadable author on both matrix entries, and asserts the two job names, that no workflow other than that one `runs-on` line in `ci.yml` names the self-hosted label (every `.github/workflows/*.yml`, including the `runs-on` default of `claude-review.yml`), and that every step that needs sudo is hosted-only.
- Product bug the Mini exposed: `team-security --detach` and `team-mechanic --detach` started their run with `nohup`, which on macOS fails with `nohup: can't detach from console: Inappropriate ioctl for device` when the caller has no console, as under the runner's launchd daemon (it would fail the same under any launchd job). The detached run never started, and the caller still printed "started". Both scripts now start the run with a new `team_spawn_detached` in `bin/team-lib.sh` (a `perl` launcher: `setsid`, SIGHUP ignored, stdin `/dev/null`, output appended to the log, the same `perl` + `POSIX::setsid` pattern `team-dispatch` already uses), and a launcher that cannot start makes the script print the reason and exit 1 instead of "started". The 6 failing checks on the Mini (the 4 detached-run checks of `team_mechanic_test.sh`, shown by the new `failed <suite>:` lines, and the 2 of `team_security_test.sh`) are reproduced on any host by a fake macOS `nohup` on `PATH`, and failed before the change.
- The isolation shards print every `FAIL` line of a failing covered suite (`failed <suite>: ...`), not only its last five lines, and the detached test prints `detached.out` when the run never writes its record, so a failure like the one above names itself in the CI log.
- Docs: `docs/config.md` (CI card), `docs/operations.md` (never approve a fork PR's workflow run without reading its workflow diff), `openspec/config.yaml` (its CI line says hosted only), `docs/scripts.md` (detach), and the `pr-tooling` and `software-team` specs.

## Trust boundary

The `runs-on` expression is routing for honest pull requests, not a security boundary. On `pull_request` GitHub runs the workflow files of the pull request's own merge commit, so a fork can edit `runs-on`, or add a workflow, that targets `[self-hosted, mini]`. What holds that back:

- The repository setting "Require approval for all external contributors" (`approval_policy` `all_external_contributors`, checked through the API): no workflow of a fork PR runs until the owner approves it. Approving a run without reading the workflow diff gives the fork's workflow the Mini, so the diff of `.github/workflows/` is read first (documented in `docs/operations.md`).
- A job-started hook on the runner (`mac-mini-setup` setup-65, added separately, not part of this change) that refuses any job that is not a push to `main` or a same-repository pull request of `ci.yml`. Until it is installed, the approval policy is the only boundary.

## Non-goals

- No change to the `windows`, `public-safety` or `gitleaks` jobs, to the Ubuntu leg, to the triggers, or to the concurrency group. `ci.yml` has no `workflow_dispatch`; none is added.
- No hosted fallback when the Mini is offline: a trusted macOS job then waits for a runner. The runner is a LaunchDaemon with `KeepAlive`; if it is down, re-running the job after the Mini is back is the fix. Reverting the `runs-on` line restores hosted macOS.
- No change to the host (`mac-mini-setup`, including the job-started hook), to the other runner on the Mini (`ori-bot`), to the repository's approval setting, or to branch protection (the required names are unchanged).
- Routing does not make a fork PR safe to approve, and nothing here relaxes the approval policy.

## Impact

- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before, except that PR code from branches of this repository (write access) now runs as `ci` on the owner's Mini instead of on a throwaway VM. `ci` is fenced from the owner's files and loopback services by `mac-mini-setup`; it can still reach the LAN and leave files in its own home and `_work`.
- An installed machine needs nothing beyond `dnw-apply`; `ci.yml` is not installed.
- `bin/team-lib.sh`, `bin/team-security` and `bin/team-mechanic` change how a detached run starts; `software-team` gains one requirement (detached runs start without a console). Nothing else in their behaviour changes, and an installed machine needs only `dnw-apply`.
- `pr-tooling` "Test discovery and CI" is modified (it said "GitHub-hosted runners only") and gains one requirement. The `feat-38-parallel-ci-tests` change modifies the same requirement and is not archived: archive it first.
