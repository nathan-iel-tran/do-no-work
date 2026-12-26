## ADDED Requirements

### Requirement: Hosted Linux leg runs in three parts
The `shard` matrix of `.github/workflows/ci.yml` SHALL hold the rows of `ubuntu-latest` as parts 1, 2 and 3 of 3 and the rows of `macos-latest` as parts 1 and 2 of 2. Each operating system's rows SHALL be complete for its own part count, and the `--check-parts` argument of every shard SHALL be its row's part count. The self-hosted macOS shards SHALL keep `JOBS=5`.

#### Scenario: Part counts differ per OS
- **WHEN** the matrix rows are read
- **THEN** `ubuntu-latest` has parts 1 to 3 of 3 and `macos-latest` has parts 1 to 2 of 2

#### Scenario: A Linux row is missing
- **WHEN** the matrix holds `ubuntu-latest` parts 1 and 3 of 3 only
- **THEN** `tests/ci_workflow_test.sh` fails
