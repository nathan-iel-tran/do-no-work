## ADDED Requirements

### Requirement: Merge group macOS leg runs on the Mini
On a `merge_group` event the `macos-latest` entry of the `test` job in `.github/workflows/ci.yml` SHALL be routed to `[self-hosted, macOS, ARM64, mini]`, and the `ubuntu-latest` entry SHALL run on `ubuntu-latest`. The job name `test (<matrix.os>)` SHALL NOT change. The steps of the `test` job SHALL NOT read `github.event_name`: the macOS `JOBS` value, the job-local temp and cache step, its cleanup step and the drive runtime cache key SHALL depend on `runner.environment`, so they apply to a merge group on the Mini as to any other job there. The routing SHALL NOT change for any other event. This requirement replaces the sentence of the `feat-60-merge-queue-ci` change that kept a merge group's macOS job off the self-hosted runner.

The Mini's job-started hook, maintained outside this repository, is the boundary: it allows a `merge_group` job only for this repository's `ci.yml` on a `refs/heads/gh-readonly-queue/main/` ref whose payload names `refs/heads/main` as base. The merge group payload does not identify a fork or Dependabot pull request, so one that a person with write access queues runs on the Mini before it merges. `docs/operations.md` SHALL say so, and that the hook must be installed on the Mini before a pull request that depends on it enters the queue.

#### Scenario: Merge group on macOS
- **WHEN** the event is `merge_group` and the matrix entry is `macos-latest`
- **THEN** the job is routed to `self-hosted, macOS, ARM64, mini`

#### Scenario: Merge group on Ubuntu
- **WHEN** the event is `merge_group` and the matrix entry is `ubuntu-latest`
- **THEN** the job runs on `ubuntu-latest`

#### Scenario: Other events unchanged
- **WHEN** the event is a fork pull request, a bot pull request, a pull request with an unreadable head repository or author, or an event `ci.yml` does not list
- **THEN** the macOS entry is routed to `macos-latest`

#### Scenario: Steps do not depend on the event
- **WHEN** the steps of the `test` job are read
- **THEN** none of them names `github.event_name`, and the `JOBS` value on the Mini is 6 as for a push
