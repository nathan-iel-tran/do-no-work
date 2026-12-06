## ADDED Requirements

### Requirement: Review diff wrapper
`scripts/claude-review-show.sh` SHALL print a pull request's diff, diffstat or log and nothing else. It SHALL take a mode (`diff`, `stat` or `log`) and zero or more paths, where every path is a file the pull request changes. It SHALL accept no option and no revision. It SHALL take its range from `REVIEW_BASE_REV` (a plain ref name) and `REVIEW_HEAD_SHA` (a full commit id) and refuse to run when either is missing or malformed. It SHALL run git with a cleared environment (no token, no `GIT_DIR`), no global config, no pager, literal pathspecs, and fsmonitor, hooks, attributes file and external diff disabled. Any refusal SHALL exit 2 with a message on stderr and no output from git.

#### Scenario: Plain call
- **WHEN** the wrapper runs with `diff`, `stat` or `log` and no path
- **THEN** it prints the pull request's diff, diffstat or log with patches for `REVIEW_BASE_REV...REVIEW_HEAD_SHA`

#### Scenario: One changed file
- **WHEN** the wrapper runs with `diff` and the path of one changed file
- **THEN** it prints only that file's diff

#### Scenario: Git arguments that write or read files
- **WHEN** the wrapper runs with `--output=<file>` or `--no-index /dev/null /proc/self/environ`
- **THEN** it exits 2 and no file is written

#### Scenario: Paths the pull request does not change
- **WHEN** the wrapper runs with a `/proc` path, a home file, a parent traversal, or a file the pull request leaves unchanged, even alongside valid paths
- **THEN** it exits 2 and prints nothing from git

#### Scenario: Revisions and options
- **WHEN** the wrapper runs with a revision, a range, an option, or an unknown mode
- **THEN** it exits 2

#### Scenario: Bad range from the environment
- **WHEN** `REVIEW_BASE_REV` is an option, `REVIEW_HEAD_SHA` is not a full commit id, or either is unset
- **THEN** it exits 2 without running a diff

#### Scenario: Repository config that runs code
- **WHEN** the checkout's git config sets `core.fsmonitor`, `core.hooksPath` or `diff.external`
- **THEN** none of them runs
