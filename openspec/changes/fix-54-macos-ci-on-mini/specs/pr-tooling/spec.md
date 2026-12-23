## MODIFIED Requirements

### Requirement: Test discovery and CI
`tests/run-all.sh` SHALL run every `tests/*_test.sh` plus the skill suites it lists, each with a timeout of `TEST_TIMEOUT` seconds (default 300), print a result table in suite order, and exit non-zero when any suite fails. It SHALL run at most `JOBS` suites at once (default: the online core count, else 4); each suite's output goes to its own log, and after the table the log of every failed suite is printed. `JOBS=1` SHALL run the suites one at a time with live output. `SUITE_DIR` (default `tests`) names the directory searched for `*_test.sh`. A suite whose required tool is missing, or that is Linux-only on another OS, SHALL be reported as skipped. `--list` SHALL print the suite names, `--only <glob>` SHALL run only suites whose name matches, and an unknown option SHALL exit 2. `.github/workflows/ci.yml` SHALL run on pull requests and pushes to `main`: the shell-syntax check, `tests/run-all.sh`, the public-safety check and the changelog check on `ubuntu-latest` and on macOS (on `macos-latest`, or on the owner's self-hosted runner as the requirement "macOS test leg runner" says); `install.ps1 -NoDeps` into a throwaway home on `windows-latest`; and gitleaks. Every job other than the macOS test leg SHALL run on a GitHub-hosted runner. It SHALL NOT name individual test files, so a new `tests/*_test.sh` runs without a workflow change.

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

## ADDED Requirements

### Requirement: macOS test leg runner
The `test` job of `.github/workflows/ci.yml` SHALL be named `test (<matrix.os>)`, so its two checks are exactly `test (ubuntu-latest)` and `test (macos-latest)`, the names branch protection requires. Its `macos-latest` entry SHALL be routed to `[self-hosted, macOS, ARM64, mini]` when the event is a push, or when the pull request's head repository is the repository itself and its author is a user (`user.type` `User`), and to `macos-latest` in every other case, including a fork, a Dependabot or other bot pull request, and a head repository or author that cannot be read. Its `ubuntu-latest` entry SHALL run on `ubuntu-latest`. No other workflow line SHALL name a self-hosted label (every file in `.github/workflows/` is checked, including the `runs-on` default of `claude-review.yml`). A step that needs `sudo` SHALL run on GitHub-hosted runners only. On a self-hosted runner a step SHALL, before any test runs, set `TMPDIR` to a fresh directory in the user's per-user temp directory (never under `RUNNER_TEMP` or any home directory) and point the npm cache and the uv cache into `RUNNER_TEMP`, and a last step that runs even when the job failed or was cancelled SHALL remove that directory. The drive runtime cache key SHALL include `runner.environment` and `runner.arch`.

The routing is not a security boundary: on `pull_request` the workflow files of the pull request's own merge commit run, so a fork can change `runs-on` itself. The repository SHALL keep the setting "Require approval for all external contributors", and the runner SHALL refuse any job that is not a push to `main` or a same-repository pull request of `ci.yml` (a job-started hook on the runner host, maintained outside this repository). A fork pull request's workflow run SHALL NOT be approved without reading its diff of `.github/workflows/`.

#### Scenario: Push to main
- **WHEN** the event is a push and the matrix entry is `macos-latest`
- **THEN** the job runs on `self-hosted, macOS, ARM64, mini`

#### Scenario: Pull request from a branch of this repository
- **WHEN** the event is a pull request whose head repository is this repository, opened by a user, and the entry is `macos-latest`
- **THEN** the job is routed to `self-hosted, macOS, ARM64, mini`

#### Scenario: Pull request from a fork
- **WHEN** the event is a pull request whose head repository is another repository and the entry is `macos-latest`
- **THEN** the job is routed to `macos-latest`

#### Scenario: Dependabot and other bot pull requests
- **WHEN** the event is a pull request from a branch of this repository opened by a bot (Dependabot, for one) and the entry is `macos-latest`
- **THEN** the job is routed to `macos-latest`, so an action bump nobody has read does not run on the Mini

#### Scenario: Head repository or author unreadable
- **WHEN** the event is a pull request with no head repository (a deleted fork) or no author
- **THEN** the job is routed to `macos-latest`

#### Scenario: A fork edits its own runs-on
- **WHEN** a fork pull request changes `runs-on` in its copy of the workflow, or adds a workflow, that targets `[self-hosted, mini]`
- **THEN** the run waits for the owner's approval under "Require approval for all external contributors", and the Mini's job-started hook refuses it

#### Scenario: Ubuntu leg
- **WHEN** the matrix entry is `ubuntu-latest`, for any event
- **THEN** the job runs on `ubuntu-latest`

#### Scenario: Only one line names the self-hosted label
- **WHEN** every file in `.github/workflows/` is searched for the self-hosted label
- **THEN** the only line that names it is the `runs-on` of the `test` job in `ci.yml`, and the `runs-on` default of `claude-review.yml` is `ubuntu-latest`

#### Scenario: Required check names
- **WHEN** the two matrix entries are named
- **THEN** the names are `test (ubuntu-latest)` and `test (macos-latest)`

#### Scenario: Temp directory outside the runner's home
- **WHEN** the macOS leg runs on the self-hosted runner
- **THEN** `TMPDIR` is a directory under the per-user temp directory, not under `/Users/ci`, and is removed at the end of the job

#### Scenario: Spotlight step is hosted only
- **WHEN** the macOS leg runs on the self-hosted runner
- **THEN** the `sudo mdutil` step is skipped
