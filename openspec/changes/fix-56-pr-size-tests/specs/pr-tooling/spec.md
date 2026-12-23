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
`.pre-commit-config.yaml` SHALL run `bin/pr-size pre-push` at the `pre-push` stage on every push and list `pre-push` in `default_install_hook_types`. `pre-push` SHALL count the pushed sha (`PRE_COMMIT_TO_REF`) against `origin/HEAD`, count a deleted branch (all-zero sha) as 0, and exit 2 when no sha is given. `local` and `pre-push` SHALL honour the `large-pr` label of the open PR for the branch (read with `gh pr list --head <branch> --state open`; for `pre-push` the branch is the remote branch being updated) when over a cap, treat no open PR as no override, and exit 2 naming the cause on a `gh` failure or when more than one open PR has that head. A non-zero exit SHALL fail the push.

#### Scenario: Oversize push
- **WHEN** the pushed sha is over a cap and its PR has no `large-pr` label
- **THEN** the pre-push hook fails

#### Scenario: Labelled PR
- **WHEN** the pushed sha is over a cap and the branch's PR carries `large-pr`
- **THEN** the hook passes

#### Scenario: Label lookup fails
- **WHEN** `gh pr list` fails
- **THEN** pr-size exits 2 with the cause

#### Scenario: Branch deletion
- **WHEN** the pushed sha is all zeros
- **THEN** nothing is counted and the hook passes

#### Scenario: Reused branch name
- **WHEN** the only PR with the branch as its head is closed and carried `large-pr`
- **THEN** the label does not override

#### Scenario: Numeric branch name
- **WHEN** the branch is named `120` and PR #120 carries `large-pr`
- **THEN** the label does not override
