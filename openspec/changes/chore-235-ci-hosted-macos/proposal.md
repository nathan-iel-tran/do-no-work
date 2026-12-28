## Why

chore-235. Measured 28 Dec 2026 over 2029 jobs from 200 `ci` runs since 26 Dec: a macOS shard queues on the Mini for p50 258 s and p90 1399 s, and runs for p50 276 s. The Mini is CPU-bound (0 to 2% idle during shards), so another runner would not help. A hosted Ubuntu shard waits p50 7 s. The repository is public, so hosted macOS minutes are free. The owner approved moving pull requests to hosted macOS on 28 Dec 2026.

## What Changes

- `.github/workflows/ci.yml`, `shard` job: the `macos-latest` matrix entry runs on `[self-hosted, macOS, ARM64, mini]` only for `push` and `merge_group`; a `pull_request` (any author, any head repository) runs on hosted `macos-latest`.
- The job names, the matrix and the `test (<os>)` aggregate job are unchanged, so the required checks stay `test (ubuntu-latest)` and `test (macos-latest)`. No check is skipped or removed and no `if:` changes.
- `tests/ci_workflow_test.sh`: the routing expectations follow.
- Docs describe the routing.

## Non-goals

- No change to `merge_group` or `push` routing, to the touched-suite scoping on pull requests, or to the Mini's job-started hook.
