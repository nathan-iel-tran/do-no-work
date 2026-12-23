## Why

fix-60. The merge queue (feat-60) requires `test (macos-latest)` for every `merge_group`, and that leg runs on a GitHub-hosted `macos-latest` runner. GitHub twice failed to supply one ("The job was not acquired by Runner of type hosted", runs 51454678178 and 51457510413), so PR #134 was dequeued twice with no test failure. Pushes to `main` and same-repo pull requests by a user already use the owner's self-hosted Mac Mini runner, which has been reliable.

The owner approved sending the merge-queue macOS leg to the Mini on 24 Dec 2026.

## What Changes

- `.github/workflows/ci.yml`, `test` job: the `runs-on` expression also routes the `macos-latest` matrix entry to `[self-hosted, macOS, ARM64, mini]` when the event is `merge_group`. The job name `test (<os>)` is unchanged, so the required checks stay `test (ubuntu-latest)` and `test (macos-latest)`.
- The macOS `JOBS` value, the job-local `TMPDIR` and cache step, the cleanup step and the drive runtime cache key all key on `runner.environment`, not on the event, so they apply to a merge group on the Mini unchanged. A test now asserts that no step of the job reads `github.event_name`.
- `tests/ci_workflow_test.sh`: the merge-group routing expectation flips from hosted to the Mini; Ubuntu on a merge group stays hosted.
- Docs: `docs/config.md` (CI card), `docs/operations.md` (merge queue section and the fork approval paragraph) describe the new routing and the accepted risk. The earlier "never on the self-hosted runner" sentence in the `feat-60-merge-queue-ci` delta is corrected so the two changes do not contradict each other when archived.

## Trust boundary and accepted risk

The routing is not a boundary; the Mini's job-started hook is (`mac-mini-setup`, change `gha-runner-merge-group`, setup-67). It allows a `merge_group` job only for this repository's `ci.yml` on a `gh-readonly-queue/main/` ref whose payload names `refs/heads/main` as base and this repository.

The `merge_group` payload does not identify a fork or Dependabot pull request. One that a person with write access adds to the queue therefore runs on the Mini before it merges, instead of only after the merge (the push to `main` runs on the Mini anyway). This is the owner's decision. Adding a pull request to the queue needs write access, so it opens nothing to people without it. This change touches no guard hook and no deny rule; after it, an agent cannot do anything new, but a queued PR's macOS test runs on the Mini.

Already-installed machines: nothing beyond `dnw-apply`. The Mini needs the new hook first (below).

## Order

This PR must not enter the merge queue until the new hook is installed on the Mini. Until then the Mini refuses `merge_group` jobs, so `test (macos-latest)` would fail and the queue would dequeue the PR.

## Non-goals

- No change to routing for `push` or `pull_request`, to the `user.type` check, to `JOBS`, or to other jobs and workflows.
- No hosted fallback when the Mini is offline.
- No change to the ruleset.
