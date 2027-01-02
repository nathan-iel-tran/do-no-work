## ADDED Requirements

### Requirement: Push to main runs the macOS shards on a hosted runner
On a `push` event the `macos-latest` entries of the `shard` job in `.github/workflows/ci.yml` SHALL run on the GitHub-hosted `macos-latest` runner, never on a self-hosted label. A `merge_group` event and a pull request by a user from a branch of this repository SHALL still route them to `[self-hosted, macOS, ARM64, mini]`. The shard names `shard (<os> <part>/<parts>)`, the required checks `test (ubuntu-latest)` and `test (macos-latest)`, the shard names the `dedupe` job asks for, and the `if:` of every job SHALL NOT change. The shard job SHALL keep a 30-minute timeout. `docs/operations.md` SHALL say what a hosted push run can miss and how to undo the routing. This requirement replaces the sentence of the pending `fix-54-macos-ci-on-mini` change that routes a push to the Mini, and its `Push to main` scenario; the rest of that routing (same-repository pull requests by a user, and the other cases staying hosted) is unchanged.

#### Scenario: Push to main
- **WHEN** the event is `push` and the matrix entry is `macos-latest`
- **THEN** the job runs on `macos-latest`

#### Scenario: Merge group and same-repo pull request
- **WHEN** the event is `merge_group`, or a pull request by a user from a branch of this repository, and the entry is `macos-latest`
- **THEN** the job is routed to `self-hosted, macOS, ARM64, mini`

#### Scenario: Dedupe still matches
- **WHEN** a push run asks the dedupe job for a merge group pass
- **THEN** it asks for `shard (macos-latest 1/2)` and `shard (macos-latest 2/2)`, the names the full plan creates
