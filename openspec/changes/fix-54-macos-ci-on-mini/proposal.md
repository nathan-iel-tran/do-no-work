## Why

fix-54: the `test (macos-latest)` check is a required status check and GitHub's shared macOS arm64 pool is at capacity. On 22 Dec 2026 every macOS job from about 09:55 UTC queued 15 minutes and was cancelled with 0 steps ("Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times"). A required check that cannot start blocks every PR.

The owner's Mac Mini now runs a self-hosted runner for this repo: `mini-1`, labels `self-hosted, macOS, ARM64, mini`, registered at repo level, run as an unprivileged `ci` user (no sudo, cannot write `/opt/homebrew`) behind a pf fence that keeps it off the owner's loopback services. The host provides `git jq gh perl python3 shellcheck gitleaks gtimeout` from `/opt/homebrew`. The Mini is an M4 with 10 cores (4 performance, 6 efficiency); GitHub's `macos-latest` has 3.

## What Changes

- `.github/workflows/ci.yml`, `test` job: the macOS entry of the matrix runs on `[self-hosted, macOS, ARM64, mini]` for pushes to `main` and for pull requests whose head repository is this repository. A pull request from a fork keeps `macos-latest` (hosted), and so does any case where the head repository cannot be read (a deleted fork): the self-hosted label is chosen only on a positive match, never on "not a fork". The Ubuntu entry is unchanged.
- The job gets an explicit `name: test (${{ matrix.os }})`, so the two required checks, `test (ubuntu-latest)` and `test (macos-latest)`, keep their names whatever the matrix or `runs-on` becomes.
- The Spotlight step (`sudo mdutil -a -i off`) runs on GitHub-hosted runners only. On the Mini `ci` has no sudo, and with sudo it would turn indexing off for the owner's whole machine.
- A step on self-hosted runners gives the job its own `TMPDIR`, a fresh directory in the runner user's per-user temp directory (where a hosted runner's `TMPDIR` already lives), removed by a last `always()` step, and points the npm and uv caches into `RUNNER_TEMP`, which the runner's job-completed hook empties, so a job leaves no temp files or package caches for the next one. `TMPDIR` is not put in `RUNNER_TEMP` because that is under `/Users/ci`, and `team-security` refuses a scratch directory under a home path (the first run on the Mini failed `team_security_test.sh` and a `team_mechanic` check in `test_isolation_2_test.sh` for that reason). (A hosted VM is thrown away; the Mini is not.) The runner's tool cache (`setup-node` and `setup-uv` downloads) stays, as it is meant to.
- The drive runtime cache key includes `runner.environment` and `runner.arch`, so a runtime built on the Mini (macOS 26, M4) is never restored on a hosted runner, or the other way round.
- `JOBS` on the Mini is 6 (the hosted macOS entry keeps 4, Ubuntu keeps its default of the core count): the 10 cores are shared with the owner's other services, which keep a load average around 3.
- `tests/ci_workflow_test.sh` (new): evaluates the `runs-on` expression for push, same-repo PR, fork PR and unreadable head repository on both matrix entries, and asserts the two job names, that the other jobs name no self-hosted label, and that every step that needs sudo is hosted-only.
- Docs: `docs/config.md` (CI card), `docs/operations.md`, `openspec/config.yaml` (its CI line says hosted only), and the `pr-tooling` spec.

## Non-goals

- No change to the `windows`, `public-safety` or `gitleaks` jobs, to the Ubuntu leg, to the triggers, or to the concurrency group. `ci.yml` has no `workflow_dispatch`; none is added.
- No hosted fallback when the Mini is offline: a trusted macOS job then waits for a runner. The runner is a LaunchDaemon with `KeepAlive`; if it is down, re-running the job after the Mini is back is the fix. Reverting the `runs-on` line restores hosted macOS.
- No change to the host (`mac-mini-setup`), to the other runner on the Mini (`ori-bot`), or to branch protection (the required names are unchanged).
- Fork PRs are not run on the Mini under any approval setting; they keep the shared pool and its capacity problem.

## Impact

- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before, except that PR code from branches of this repository (write access) now runs as `ci` on the owner's Mini instead of on a throwaway VM. `ci` is fenced from the owner's files and loopback services by `mac-mini-setup`; it can still reach the LAN and leave files in its own home and `_work`.
- An installed machine needs nothing beyond `dnw-apply`; `ci.yml` is not installed.
- `pr-tooling` "Test discovery and CI" is modified (it said "GitHub-hosted runners only") and gains one requirement. The `feat-38-parallel-ci-tests` change modifies the same requirement and is not archived: archive it first.
