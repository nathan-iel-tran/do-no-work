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
`.pre-commit-config.yaml` SHALL run `bin/pr-size pre-push` at the `pre-push` stage and list `pre-push` in `default_install_hook_types`. pre-commit runs the hook for the first non-deleted ref of a push only, so `pre-push` SHALL count the one sha in `PRE_COMMIT_TO_REF` against `origin/HEAD` first and exit 0 without calling `gh` when it is within both caps. Only when over a cap SHALL it take the PR from `PRE_COMMIT_REMOTE_BRANCH`, using `gh pr list --head <branch> --state open`. With one open PR it SHALL count against that PR's base (`<remote>/<baseRefName>`), honour the `large-pr` label, and exit 1 only when over a cap without the label. With no open PR it SHALL count against `origin/HEAD`, print the over-cap summary as a warning and exit 0, because the label cannot exist before the PR. It SHALL exit 2 naming the cause when no sha is given, `gh` fails, more than one open PR has that head, or the PR's base has no remote ref. `local` SHALL still exit 1 when over a cap without a labelled open PR.

#### Scenario: Oversize PR without the label
- **WHEN** the pushed sha is over a cap and its open PR has no `large-pr` label
- **THEN** the pre-push hook exits 1

#### Scenario: Labelled PR
- **WHEN** the pushed sha is over a cap and the branch's open PR carries `large-pr`
- **THEN** the hook passes

#### Scenario: Small push without gh
- **WHEN** the pushed sha is within both caps and `gh` fails or is not installed
- **THEN** the hook exits 0 without calling `gh`

#### Scenario: First push of an oversize branch
- **WHEN** the pushed sha is over a cap and the branch has no open PR
- **THEN** the hook prints a warning with the totals and exits 0

#### Scenario: Stacked PR
- **WHEN** PR B has PR A's branch as its base and the push is B's head
- **THEN** the lines are counted against A's branch, not `origin/HEAD`

#### Scenario: Label lookup fails
- **WHEN** `gh pr list` fails
- **THEN** pr-size exits 2 with the cause

#### Scenario: Reused branch name
- **WHEN** the only PR with the branch as its head is closed and carried `large-pr`
- **THEN** the label does not override

#### Scenario: Numeric branch name
- **WHEN** the branch is named `120` and PR #120 carries `large-pr`
- **THEN** the label does not override
