## ADDED Requirements

### Requirement: Pull request macOS shards run on hosted runners
The `macos-latest` entry of the `shard` job in `.github/workflows/ci.yml` SHALL be routed to `[self-hosted, macOS, ARM64, mini]` only on a `push` or `merge_group` event, and SHALL run on `macos-latest` on every other event, including a pull request from the same repository by a user. The `ubuntu-latest` entry SHALL always run on `ubuntu-latest`. The job and check names SHALL NOT change.

#### Scenario: Pull request on macOS
- **WHEN** the event is `pull_request`, whoever opened it and from whichever repository
- **THEN** the macOS shard runs on `macos-latest`

#### Scenario: Push or merge group on macOS
- **WHEN** the event is `push` or `merge_group`
- **THEN** the macOS shard is routed to `self-hosted, macOS, ARM64, mini`
