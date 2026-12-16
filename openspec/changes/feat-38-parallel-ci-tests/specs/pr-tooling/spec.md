## MODIFIED Requirements

### Requirement: Test discovery and CI
`tests/run-all.sh` SHALL run every `tests/*_test.sh` plus the skill suites it lists, each with a timeout of `TEST_TIMEOUT` seconds (default 300), print a result table in suite order, and exit non-zero when any suite fails. It SHALL run at most `JOBS` suites at once (default: the online core count, else 4); each suite's output goes to its own log, and after the table the log of every failed suite is printed. `JOBS=1` SHALL run the suites one at a time with live output. `SUITE_DIR` (default `tests`) names the directory searched for `*_test.sh`. A suite whose required tool is missing, or that is Linux-only on another OS, SHALL be reported as skipped. `--list` SHALL print the suite names, `--only <glob>` SHALL run only suites whose name matches, and an unknown option SHALL exit 2. `.github/workflows/ci.yml` SHALL run on pull requests and pushes to `main` using GitHub-hosted runners only: the shell-syntax check, `tests/run-all.sh`, the public-safety check and the changelog check on `ubuntu-latest` for pull requests and on `ubuntu-latest` and `macos-latest` for pushes to `main`; `install.ps1 -NoDeps` into a throwaway home on `windows-latest`; and gitleaks. It SHALL NOT name individual test files, so a new `tests/*_test.sh` runs without a workflow change.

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

#### Scenario: Failed suite in a parallel run
- **WHEN** one suite fails under `JOBS` greater than 1
- **THEN** the table marks it FAIL, its full log is printed after the table, and the exit code is non-zero

#### Scenario: Serial run
- **WHEN** `JOBS=1`
- **THEN** suites run one at a time and their output streams live

#### Scenario: Pull request matrix
- **WHEN** the `ci` workflow runs for a pull request
- **THEN** the `test` job runs on `ubuntu-latest` only, and on a push to `main` it also runs on `macos-latest`
