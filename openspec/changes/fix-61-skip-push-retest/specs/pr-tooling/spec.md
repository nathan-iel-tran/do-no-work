## ADDED Requirements

### Requirement: A push to main does not repeat the tests a merge group passed
`scripts/ci-push-dedupe.sh <owner/repo> <sha> <workflow-file> <job-name>...` SHALL query the GitHub API for runs of the workflow with `event=merge_group` and `head_sha=<sha>`, read the jobs of the latest attempt of each, and print `skip=true` only when, in one run whose event is `merge_group` and whose `head_sha` equals `<sha>`, every named job has the conclusion `success`. In every other case it SHALL print `skip=false` and a `reason` line: no such run, a named job missing, not `success` (failed, skipped, cancelled or still running), a run of another event or SHA, an API error or unreadable output. It SHALL NOT print `skip=true` unless it read the answer from the API and counted one `success` job for each named job. An API error, an empty or unreadable answer, a missing `jq` or a temporary directory that cannot be made SHALL print `skip=false`, write a `::warning::` naming the failure, and exit 0. It SHALL print the two lines to `$GITHUB_OUTPUT` when that is set, and exit 2 only for wrong arguments. A request that hangs ends at the job's timeout, which fails `dedupe`; the `test` jobs still run.

With `--before <sha>` and one or more `--unless-changed <path>`, it SHALL also print `skip=false` when the compare API's change list for `<before>...<sha>` names one of the paths (as `filename` or `previous_filename`), and when that change list cannot be read, is empty or unparsable, or has 100 files or more (it may be cut off); it SHALL not request the change list when no merge group run qualified. `--before` without `--unless-changed`, the reverse, a `--before` that is not 40 hex characters, a path with characters outside letters, digits and `._@/-`, and an unknown option SHALL exit 2.

In `.github/workflows/ci.yml` a `dedupe` job SHALL run only on `push`, on a GitHub-hosted runner, with `actions: read` and a timeout of at most 10 minutes, and run the script for `github.sha` with the names `test (ubuntu-latest)` and `test (macos-latest)`, `--before` set to `github.event.before` (through an environment variable) and one `--unless-changed` for every file that a cache key of the `test` job is hashed from (today `drive/package-lock.json`), because only a run on `main` saves a cache that every branch can restore. The `test` job SHALL need `dedupe` and run unless `dedupe` ran and output `skip` equal to `true`; `!cancelled()` SHALL be part of its `if`, so a skipped or failed `dedupe` never skips the tests. The job name `test (<matrix.os>)` SHALL NOT change, so the required checks stay `test (ubuntu-latest)` and `test (macos-latest)`. `public-safety`, `windows` and `gitleaks` SHALL NOT depend on `dedupe`.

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

#### Scenario: Stacked groups and several PRs in a group
- **WHEN** the queue builds several groups at once, one group holds several PRs, and the push to `main` lands the head commit of the last group merged
- **THEN** the script looks only at the `merge_group` run whose `head_sha` is that pushed SHA, and a green run for an earlier group's head does not make it print `skip=true`

#### Scenario: Pull request and merge group
- **WHEN** the event is `pull_request` or `merge_group`
- **THEN** `dedupe` is skipped and the `test` jobs run

#### Scenario: Dedupe job failed
- **WHEN** `dedupe` fails and has no `skip` output
- **THEN** the `test` jobs run

#### Scenario: Push that changes a cached file
- **WHEN** the merge group run passed both test jobs and the push from `before` to `sha` changes `drive/package-lock.json`
- **THEN** the script prints `skip=false` with a reason naming the file, and the `test` jobs run and save the cache for `main`

#### Scenario: Change list cannot be trusted
- **WHEN** the compare request fails, its answer is empty or not JSON, or it lists 100 files or more
- **THEN** the script prints `skip=false`, writes a `::warning::`, and the `test` jobs run

#### Scenario: Empty answer
- **WHEN** the runs list or the jobs list comes back empty or only whitespace
- **THEN** the script prints `skip=false`, writes a `::warning::`, and the `test` jobs run

## MODIFIED Requirements

### Requirement: Test discovery and CI
`tests/run-all.sh` SHALL run every `tests/*_test.sh` plus the skill suites it lists, each with a timeout of `TEST_TIMEOUT` seconds (default 300), print a result table in suite order, and exit non-zero when any suite fails. It SHALL run at most `JOBS` suites at once (default: the online core count, else 4); each suite's output goes to its own log, and after the table the log of every failed suite is printed. `JOBS=1` SHALL run the suites one at a time with live output. `SUITE_DIR` (default `tests`) names the directory searched for `*_test.sh`. A suite whose required tool is missing, or that is Linux-only on another OS, SHALL be reported as skipped. `--list` SHALL print the suite names, `--only <glob>` SHALL run only suites whose name matches, and an unknown option SHALL exit 2. `.github/workflows/ci.yml` SHALL run on pull requests and pushes to `main`: the shell-syntax check, `tests/run-all.sh`, the public-safety check and the changelog check on `ubuntu-latest` and on macOS (on `macos-latest`, or on the owner's self-hosted runner as the requirement "macOS test leg runner" says); `install.ps1 -NoDeps` into a throwaway home on `windows-latest`; and gitleaks. A push to `main` whose merge group already passed those test jobs on the same commit skips them, as the requirement "A push to main does not repeat the tests a merge group passed" says; the merge group run is the one that ran them. Every job other than the macOS test leg SHALL run on a GitHub-hosted runner. It SHALL NOT name individual test files, so a new `tests/*_test.sh` runs without a workflow change.

#### Scenario: New test is picked up
- **WHEN** a file `tests/new_test.sh` is added
- **THEN** `tests/run-all.sh --list` includes `new_test.sh` and `ci.yml` needs no change

#### Scenario: Filtered run
- **WHEN** the user runs `tests/run-all.sh --only 'ci_discovery*'`
- **THEN** only that suite runs and the table lists it

#### Scenario: Unknown option
- **WHEN** the user runs `tests/run-all.sh --bogus`
- **THEN** it prints `unknown option: --bogus` and exits 2

#### Scenario: Suites run concurrently
- **WHEN** four suites that each sleep one second run with `JOBS=4`
- **THEN** the run finishes in well under four seconds and the table lists all four in order

#### Scenario: Push that a merge group already tested
- **WHEN** a push to `main` lands a commit whose merge group run passed both test jobs
- **THEN** the push run's test jobs are skipped and the merge group run is the record of those tests
