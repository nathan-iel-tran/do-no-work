## ADDED Requirements

### Requirement: Test lines have their own cap
`bin/pr-size` SHALL count lines in paths matching a `test` glob of `.github/pr-size.conf` (default `tests/*_test.sh`) separately from code, hold them to `test_limit` (default 1000) and code to `limit` (default 500), and print both totals. A path under `tests/` that matches no `test` glob SHALL count as code. The `large-pr` label SHALL override either cap. Config SHALL be read at the base commit.

#### Scenario: Test-heavy PR
- **WHEN** a PR changes 300 code lines and 900 lines of `tests/x_test.sh`
- **THEN** pr-size exits 0 and prints both totals

#### Scenario: Code-heavy PR
- **WHEN** a PR changes 501 code lines
- **THEN** pr-size exits 1

#### Scenario: Test helper counts as code
- **WHEN** a PR changes 400 lines of `tests/x_lib.sh` and 200 of `bin/y`
- **THEN** the code total is 600 and pr-size exits 1

#### Scenario: Tests over their cap
- **WHEN** a PR changes 1001 lines of `tests/x_test.sh`
- **THEN** pr-size exits 1 unless the `large-pr` label is set

### Requirement: Oversize caught before push
`.pre-commit-config.yaml` SHALL run `bin/pr-size local` at the `pre-push` stage. A non-zero exit, including exit 2 when the diff cannot be counted, SHALL fail the push.

#### Scenario: Oversize push
- **WHEN** the branch is over a cap
- **THEN** the pre-push hook fails
