## ADDED Requirements

### Requirement: Comment rule caught before push
`.pre-commit-config.yaml` SHALL run `scripts/comment-check.sh` at the `pre-push` stage. The script SHALL read `.github/workflows/comment-check.yml` at the pushed commit (`PRE_COMMIT_TO_REF`, else `HEAD`), take the 40-hex SHA from its `uses: <owner>/<repo>/.github/workflows/comment-check.yml@<sha>` line, fetch `scripts/check-comments.sh` and `scripts/comment-scan.awk` at that SHA from `<owner>/<repo>` with `curl` into a cache directory keyed by owner, repo and SHA (fetching once per SHA), and run `check-comments.sh origin/HEAD <pushed sha>`. It SHALL exit 0 when the checker finds nothing, print each finding as `<file>:<line>: <message>` and exit 1 when it finds something, and exit 2 naming the cause when the workflow's pin is not a 40-hex SHA, a file cannot be fetched or stored, the pushed commit or `origin/HEAD` cannot be resolved, or the checker fails for another reason. With no `.github/workflows/comment-check.yml` at the pushed commit it SHALL print one line and exit 0. After a finding it SHALL read the open PRs whose head is the pushed branch (`PRE_COMMIT_REMOTE_BRANCH`, else the current branch) with `gh pr list --head <branch> --state open --json labels` and exit 0 only when exactly one exists and it carries the `comments-ok` label; with no PR, two PRs, a missing `gh` or a `gh` failure it SHALL still exit 1 and say why. It SHALL NOT call `gh` when the checker finds nothing.

#### Scenario: Narration comment
- **WHEN** the pushed commit adds a comment the pinned checker rejects and the branch has no open PR
- **THEN** the hook prints `<file>:<line>: <message>` and exits 1

#### Scenario: Clean push
- **WHEN** the pushed commit adds no disallowed comment
- **THEN** the hook exits 0 without calling `gh`, even when `gh` is not installed

#### Scenario: Pushed commit, not the checkout
- **WHEN** the checked-out branch is clean but `PRE_COMMIT_TO_REF` names a commit that adds a disallowed comment
- **THEN** the hook exits 1

#### Scenario: One fetch per pin
- **WHEN** the hook runs twice with the same pin
- **THEN** `curl` fetches the two checker files on the first run only

#### Scenario: Checker cannot be fetched
- **WHEN** `curl` fails and the cache is empty
- **THEN** the hook exits 2 naming the URL, and no partial cache is left behind

#### Scenario: Pin is not a SHA
- **WHEN** the workflow's `uses:` line ends in `@main`
- **THEN** the hook exits 2 without calling `curl`

#### Scenario: Override label
- **WHEN** the checker finds a comment and the branch's one open PR carries `comments-ok`
- **THEN** the hook exits 0 and says the label overrides

#### Scenario: Label cannot be read
- **WHEN** the checker finds a comment and `gh pr list` fails
- **THEN** the hook exits 1 and names the lookup failure after the findings

#### Scenario: Repo without the rule
- **WHEN** the pushed commit has no `.github/workflows/comment-check.yml`
- **THEN** the hook prints one line, exits 0 and does not call `curl`
