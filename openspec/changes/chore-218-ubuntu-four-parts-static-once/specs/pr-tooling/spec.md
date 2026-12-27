## ADDED Requirements

### Requirement: Hosted Linux leg runs in four parts
The `shard` matrix of `.github/workflows/ci.yml` SHALL hold the rows of `ubuntu-latest` as parts 1 to 4 of 4 and the rows of `macos-latest` as parts 1 and 2 of 2. Each operating system's rows SHALL be complete for its own part count.

#### Scenario: Part counts differ per OS
- **WHEN** the matrix rows are read
- **THEN** `ubuntu-latest` has parts 1 to 4 of 4 and `macos-latest` has parts 1 to 2 of 2

#### Scenario: A Linux row is missing
- **WHEN** the matrix holds `ubuntu-latest` parts 1 to 3 of 4 only
- **THEN** `tests/ci_workflow_test.sh` fails

### Requirement: Tree-wide static checks run once
The shell syntax check, the `--check-parts` coverage check for every part count in the matrix and the changelog fragment check SHALL run in one `static` job of `ci.yml`, and the shard jobs SHALL NOT run the coverage or changelog checks. Because the syntax check depends on the shell version, the first macOS shard SHALL also run it with the macOS bash. The `test (<os>)` aggregator SHALL need `static` and fail unless `static` and every shard job succeeded.

#### Scenario: Static check fails
- **WHEN** the `static` job fails and every shard passes
- **THEN** `test (ubuntu-latest)` and `test (macos-latest)` fail

#### Scenario: Shards skip the static checks
- **WHEN** the steps of the shard job are read
- **THEN** none runs `--check-parts` or `changelog.sh check`, and only a macOS part 1 step runs `bash -n`
