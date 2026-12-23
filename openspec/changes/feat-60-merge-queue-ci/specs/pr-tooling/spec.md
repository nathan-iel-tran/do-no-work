## ADDED Requirements

### Requirement: CI reports for the merge queue
`.github/workflows/ci.yml` SHALL also run on `merge_group` events. Every required check (`test (ubuntu-latest)`, `test (macos-latest)`, `gitleaks`, `public-safety`) SHALL be a job of `ci.yml`, so each reports for a merge group. On a merge group the `macos-latest` entry SHALL run on `macos-latest`, never on the self-hosted runner, and the other routing rules SHALL NOT change. `public-safety` SHALL take its checker script from the merge group's base SHA. No required check SHALL be a job that runs on `pull_request` only. `docs/operations.md` SHALL list the owner steps that turn the merge queue on.

#### Scenario: Merge group on macOS
- **WHEN** the event is `merge_group` and the matrix entry is `macos-latest`
- **THEN** the job runs on `macos-latest`

#### Scenario: Merge group on Ubuntu
- **WHEN** the event is `merge_group` and the matrix entry is `ubuntu-latest`
- **THEN** the job runs on `ubuntu-latest`

#### Scenario: Public safety script source
- **WHEN** the event is `merge_group`
- **THEN** `public-safety` checks out its script from `github.event.merge_group.base_sha`

### Requirement: Linux tests run without a terminal
On Linux the `Tests` step of `ci.yml` SHALL run `tests/run-all.sh` with no controlling terminal (`setsid -w`), stdin from `/dev/null`, and `TMPDIR` set to a trailing-slash path through a symlink.

#### Scenario: Wrapper present
- **WHEN** `ci.yml` is read
- **THEN** the Linux Tests step runs `run-all.sh` under `setsid -w` with stdin `/dev/null` and a symlinked, trailing-slash `TMPDIR`

### Requirement: Bootstrap keeps the merge queue
`bin/repo-bootstrap` SHALL carry an existing `merge_queue` rule of `protect-main` over unchanged when it rewrites the ruleset, and SHALL write "require up to date" off.

#### Scenario: Rerun with the queue on
- **WHEN** `protect-main` has a `merge_queue` rule and `repo-bootstrap` runs again
- **THEN** the ruleset it writes holds the same `merge_queue` rule
