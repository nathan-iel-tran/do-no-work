## ADDED Requirements

### Requirement: The Mini keeps the drive runtime on disk
In `.github/workflows/ci.yml` the `shard` job SHALL restore the drive runtime Actions cache only when `runner.environment` is `github-hosted`. On a self-hosted runner it SHALL set `DNW_DRIVE_HOME` to `$RUNNER_TOOL_CACHE/dnw-drive`, a directory per runner instance that survives jobs, and run `bin/dnw-drive setup` there; on a hosted runner it SHALL keep `$RUNNER_TEMP/dnw-drive-runtime`. It SHALL export the chosen `DNW_DRIVE_HOME` for later steps.

#### Scenario: Self-hosted shard
- **WHEN** a shard job runs on the Mini
- **THEN** no cache is restored and the runtime is built once per lock hash in the runner's tool cache

#### Scenario: Hosted shard
- **WHEN** a shard job runs on a GitHub-hosted runner
- **THEN** the drive runtime cache is restored under its existing key
