## ADDED Requirements

### Requirement: Files only some suites use do not force the full macOS plan
`scripts/ci-plan.sh` SHALL NOT treat `tests/suite-seconds*.txt`, a `tests/` file other than `tests/run-all.sh` and `tests/isolation*.sh` (helpers and fixtures; a top-level `tests/<name>_test.sh` is a suite whatever its name), or a `.github/workflows/*.yml` file other than `ci.yml` as a CI file; it SHALL pass them to `scripts/ci-touched-suites.sh`. `tests/run-all.sh`, `tests/isolation*.sh`, `scripts/ci-*.sh`, `.github/workflows/ci.yml` and every other `.github/` file SHALL still give the full plan. `scripts/ci-touched-suites.sh` SHALL print `full` for `tests/run-all.sh`, `tests/isolation*.sh` and every `tests/` file the runner sources, with the file that library compiles (`tests/stub_lib.sh`, `tests/stub_shim.c`). It SHALL map a `tests/` helper or fixture to the suites that name its file name or glob its directory, through helpers that name helpers, found by searching the tracked files, and SHALL print `full` when no suite names it. It SHALL map a file under `scripts/review-eval/` to the suites that name it, or any file of that directory that names it or loads it through a glob of its directory (`<dir>/*`, quoted or not), followed through the directory; it SHALL print `full` when a file outside that directory sources it or when nothing names it. This replaces, for the pending changes `chore-226-ci-plan-macos-scope` (CI files) and `fix-65-macos-touched-suites` (shared code), their rules that any `tests/` file that is not a top-level `tests/<name>_test.sh`, `tests/suite-seconds*.txt` and any `.github/` path force the full plan, and, for `feat-203-mac-scoped-merge-group`, the sentence that keeps `tests/suite-seconds.Linux.txt` on its existing treatment, for those files only; and, for `fix-65-macos-touched-suites`, its rules that a non-prose path containing `lib` and a file that another file sources print `full` (for `tests/` helpers and for the files of `scripts/review-eval/`, which are followed through their directory instead), and its rule that the lookup goes one script away and no further (for `scripts/review-eval/` only, which follows files that name files inside the directory transitively).

#### Scenario: A suite-seconds file
- **WHEN** a pull request changes only `tests/suite-seconds.txt`
- **THEN** one macOS part runs the suites that name the file and `portability_test.sh`, not the full set

#### Scenario: A helper no suite names
- **WHEN** a pull request changes a `tests/` helper that no suite or helper names
- **THEN** the plan is full

#### Scenario: A workflow other than ci.yml
- **WHEN** a pull request changes `.github/workflows/pr-size.yml` only
- **THEN** one macOS part runs `ci_workflow_test.sh`, the suites that name the file and `portability_test.sh`

#### Scenario: Files that stay full
- **WHEN** a pull request changes `tests/run-all.sh`, `tests/isolation-suites.sh`, `tests/isolation_lib.sh`, `tests/stub_lib.sh`, `tests/stub_shim.c` (the shim the runner builds on every run), `scripts/ci-plan.sh` or `.github/workflows/ci.yml`
- **THEN** both macOS parts run everything

#### Scenario: A review-eval library sourced from outside
- **WHEN** a file under `scripts/review-eval/lib` is sourced by a file outside `scripts/review-eval/`
- **THEN** the answer is `full`
