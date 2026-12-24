## ADDED Requirements

### Requirement: Comment rule caught before push
`.pre-commit-config.yaml` SHALL run `scripts/comment-check.sh` at the `pre-push` stage. The script SHALL read `.github/workflows/comment-check.yml` at the pushed commit (`PRE_COMMIT_TO_REF`, else `HEAD`), take the repository from its `uses: <owner>/<repo>/.github/workflows/comment-check.yml@<sha>` line and the 40-hex commit from its `ref:` input (else the `uses:` SHA), fetch `scripts/check-comments.sh` and `scripts/comment-scan.awk` at that commit from `<owner>/<repo>` with `curl` into a cache directory keyed by owner, repo and commit (fetching once per commit, each file under a 20 second limit), and run `check-comments.sh origin/HEAD <pushed sha>`. It SHALL exit 0 when the checker finds nothing, print each finding as `<file>:<line>: <message>` and exit 1 when it finds something, and exit 2 naming the cause when the `uses:` SHA or the `ref:` input is not a 40-hex SHA, the repository name is not `<owner>/<repo>` with a repo other than `.` or `..`, neither `XDG_CACHE_HOME` nor `HOME` is set, `curl` is missing, a file cannot be fetched, is empty or cannot be stored, the pushed commit or `origin/HEAD` cannot be resolved, or the checker fails for another reason. With no `.github/workflows/comment-check.yml` at the pushed commit it SHALL print one line and exit 0. After a finding it SHALL read the open PRs whose head is the pushed branch (`PRE_COMMIT_REMOTE_BRANCH`, else the current branch) with `gh pr list --head <branch> --state open --json labels` and exit 0 only when exactly one exists and it carries the `comments-ok` label; with no PR, two PRs, a missing `gh` or a `gh` failure it SHALL still exit 1 and say why. It SHALL NOT call `gh` when the checker finds nothing.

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

#### Scenario: Half a fetch
- **WHEN** the first checker file arrives and the second fails or is empty
- **THEN** the hook exits 2 and leaves no cache directory and no temporary directory, and the next run fetches both again

#### Scenario: Pin is not a SHA
- **WHEN** the workflow's `uses:` line ends in `@main`, or its `ref:` input is not 40-hex
- **THEN** the hook exits 2 without calling `curl`

#### Scenario: The ref input names the scripts
- **WHEN** the workflow's `ref:` input differs from the `uses:` SHA
- **THEN** the checker is fetched at the `ref:` commit, which is what CI loads the scripts from

#### Scenario: Repository that would leave the cache
- **WHEN** the `uses:` line names `acme/../.github/workflows/comment-check.yml@<sha>`
- **THEN** the hook exits 2 without calling `curl` and creates nothing outside its cache directory

#### Scenario: No cache location
- **WHEN** neither `XDG_CACHE_HOME` nor `HOME` is set
- **THEN** the hook exits 2 saying the checker has nowhere to be cached, without calling `curl`

#### Scenario: Override label
- **WHEN** the checker finds a comment and the branch's one open PR carries `comments-ok`
- **THEN** the hook exits 0 and says the label overrides

#### Scenario: Label cannot be read
- **WHEN** the checker finds a comment and `gh pr list` fails
- **THEN** the hook exits 1 and names the lookup failure after the findings

#### Scenario: Repo without the rule
- **WHEN** the pushed commit has no `.github/workflows/comment-check.yml`
- **THEN** the hook prints one line, exits 0 and does not call `curl`
