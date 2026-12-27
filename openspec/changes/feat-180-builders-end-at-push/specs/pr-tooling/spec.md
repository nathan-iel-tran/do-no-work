## ADDED Requirements

### Requirement: Waiting for a batch of PRs without a model
`pr-wait-settled <owner/repo> <pr-number>...` SHALL poll the checks of every named PR until each has settled or `PR_WAIT_SETTLED_TIMEOUT` seconds (default 1200) have passed, every `PR_WAIT_SETTLED_INTERVAL` seconds (default 15), and print nothing per poll. At the end it SHALL print one line per PR holding the PR number, its full head SHA and the state: `green`, `red:` with each red check name and its run ID, `pending:` with the count of unfinished checks on timeout, or `none reported` when no check has appeared after `PR_WAIT_SETTLED_EMPTY_GRACE` seconds (default 60). Passing conclusions are `success`, `skipped` and `neutral`. It SHALL exit 0 when every PR is green, 1 when any PR is red, pending or has no checks, and 2 on a usage error, a missing `gh` or `jq`, or a failed fetch, in which case it SHALL show gh's own error.

A check re-run SHALL supersede its earlier attempt, matched by workflow name and check name together: same-named checks of different workflows are separate checks, so a red one is never hidden by a green one. A queued check with no start time SHALL count as the newest attempt and keep its PR pending.

It SHALL run `gh` with `AI_AGENT` and `CLAUDECODE` removed from its environment, so the hint block gh prints to stderr under those variables never reaches the caller's output, while a real gh error is still shown.

#### Scenario: All green
- **WHEN** every check on every named PR concluded `success`
- **THEN** it prints one `green` line per PR and exits 0

#### Scenario: One red
- **WHEN** a check on one PR failed
- **THEN** its line is `red:` with the check name and run ID and the exit is 1

#### Scenario: Timeout
- **WHEN** checks are still running after the timeout
- **THEN** the line is `pending:` with the count and the exit is 1

#### Scenario: Same job name in two workflows
- **WHEN** workflow `ci` has a failed job `test` and workflow `macos` has a passing job `test`
- **THEN** the line is `red:` with `test` and the `ci` run ID

#### Scenario: Queued check
- **WHEN** one workflow's job is queued with no start time and another's has finished
- **THEN** the line is `pending:` with the count

#### Scenario: gh prints the hint
- **WHEN** `AI_AGENT` is set and gh would print its wait hint
- **THEN** the watcher's output holds no hint
