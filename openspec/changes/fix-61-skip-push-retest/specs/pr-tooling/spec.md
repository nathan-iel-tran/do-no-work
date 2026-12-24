## ADDED Requirements

### Requirement: A push to main does not repeat the tests a merge group passed
`scripts/ci-push-dedupe.sh <owner/repo> <sha> <workflow-file> <job-name>...` SHALL query the GitHub API for runs of the workflow with `event=merge_group` and `head_sha=<sha>`, read the jobs of the latest attempt of each, and print `skip=true` only when, in one run whose event is `merge_group` and whose `head_sha` equals `<sha>`, every named job has the conclusion `success`. In every other case it SHALL print `skip=false` and a `reason` line: no such run, a named job missing, not `success` (failed, skipped, cancelled or still running), a run of another event or SHA, an API error or unreadable output. It SHALL NOT print `skip=true` unless it read the answer from the API. An API error or unreadable output SHALL also write a `::warning::` naming the failure. It SHALL print the two lines to `$GITHUB_OUTPUT` when that is set, and exit 2 only for wrong arguments.

In `.github/workflows/ci.yml` a `dedupe` job SHALL run only on `push`, on a GitHub-hosted runner, with `actions: read`, and run the script for `github.sha` with the names `test (ubuntu-latest)` and `test (macos-latest)`. The `test` job SHALL need `dedupe` and run unless `dedupe` ran and output `skip` equal to `true`; `!cancelled()` SHALL be part of its `if`, so a skipped or failed `dedupe` never skips the tests. The job name `test (<matrix.os>)` SHALL NOT change, so the required checks stay `test (ubuntu-latest)` and `test (macos-latest)`. `public-safety`, `windows` and `gitleaks` SHALL NOT depend on `dedupe`.

#### Scenario: Merge group passed the same SHA
- **WHEN** a push to `main` has a `merge_group` run of `ci.yml` on the same SHA whose `test (ubuntu-latest)` and `test (macos-latest)` jobs succeeded
- **THEN** `dedupe` outputs `skip=true`, the `test` jobs are skipped, and the push run concludes `success`

#### Scenario: Merge group run still finishing
- **WHEN** the merge group run is still in progress because a job that is not named (for example `windows`) has not finished, and both named jobs succeeded
- **THEN** the script prints `skip=true`

#### Scenario: Commit reached main another way
- **WHEN** no `merge_group` run exists for the pushed SHA
- **THEN** the script prints `skip=false` and the `test` jobs run

#### Scenario: Merge group did not pass
- **WHEN** a named job of the merge group run is red, cancelled, skipped or missing
- **THEN** the script prints `skip=false` and the `test` jobs run

#### Scenario: Run for another SHA or event
- **WHEN** the API returns a run whose `head_sha` is not the pushed SHA or whose event is not `merge_group`
- **THEN** it is ignored and the script prints `skip=false` unless another run qualifies

#### Scenario: The API cannot be read
- **WHEN** a request fails or its output is not the expected JSON
- **THEN** the script prints `skip=false`, writes a `::warning::`, and the `test` jobs run

#### Scenario: Pull request and merge group
- **WHEN** the event is `pull_request` or `merge_group`
- **THEN** `dedupe` is skipped and the `test` jobs run

#### Scenario: Dedupe job failed
- **WHEN** `dedupe` fails and has no `skip` output
- **THEN** the `test` jobs run
