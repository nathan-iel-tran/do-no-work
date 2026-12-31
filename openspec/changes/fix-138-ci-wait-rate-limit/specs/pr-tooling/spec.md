## MODIFIED Requirements

### Requirement: Waiting for CI
`ci-wait <pr-number> [-R owner/repo]` SHALL poll the PR's checks with `gh pr view --json statusCheckRollup`, print one line `<name>: <result>` per check (`pending` while unfinished), and exit 0 only when at least one check exists, all have finished, and each concluded `success`, `skipped` or `neutral`. It SHALL exit 1 when a finished check has any other conclusion, when no check has appeared after `CI_WAIT_EMPTY_GRACE` seconds (default 60; it prints `no checks reported after <N>s` to stderr), and when checks are still pending after `CI_WAIT_TIMEOUT` seconds (default 1200; it prints the current results and `timed out after <N>s`). It SHALL poll every `CI_WAIT_INTERVAL` seconds (default 15). A missing or non-numeric PR number, an unknown flag, a `CI_WAIT_*` value that is not a whole number of seconds (it names the variable), a missing `gh` or `jq`, or a failed fetch SHALL exit 2, except a fetch that fails with a GitHub rate limit. On `API rate limit exceeded` or `API rate limit already exceeded` it SHALL read `.resources.graphql.reset` from `gh api rate_limit`, print `ci-wait: rate limited, waiting until <UTC time>` to stderr, wait until that reset, but at least `CI_WAIT_INTERVAL` seconds and at most `CI_WAIT_LIMIT_RECHECK` seconds (default 60), and poll again, where `<UTC time>` is the time of that next poll; on `secondary rate limit` it SHALL print the same line and wait `CI_WAIT_SECONDARY_WAIT` seconds (default 60, a test hook) first. The reported reset is advisory: while polls stay rate limited it SHALL keep waiting and polling, whether or not the reset has passed. It SHALL never sleep past `CI_WAIT_TIMEOUT`: when a rate-limited poll comes at or after the timeout, or its wait would pass it, it SHALL wait only until the timeout, print the last check results it read (when it read any), print `timed out after <N>s (rate limited until <UTC time>)` to stderr, or `timed out after <N>s (still rate limited after the reported reset <UTC time>)` when the reported reset is not in the future, and exit 1. When `gh api rate_limit` itself fails, or its graphql reset is missing or not a whole number, it SHALL exit 2 printing the errors.

#### Scenario: All green
- **WHEN** every check is `COMPLETED` with conclusion `SUCCESS`
- **THEN** each check is printed as `<name>: success` and the exit code is 0

#### Scenario: One failure
- **WHEN** one check concluded `FAILURE`
- **THEN** it is printed as `<name>: failure` and the exit code is 1

#### Scenario: Checks not registered yet
- **WHEN** the first polls return no checks and a later poll returns one successful check within the grace period
- **THEN** the exit code is 0

#### Scenario: Never any checks
- **WHEN** no check appears for the whole grace period
- **THEN** the exit code is 1

#### Scenario: Still running at the timeout
- **WHEN** a check is still in progress when `CI_WAIT_TIMEOUT` expires
- **THEN** the exit code is 1

#### Scenario: Rate limit resets inside the timeout
- **WHEN** the first poll fails with `API rate limit exceeded`, `gh api rate_limit` reports a reset a few seconds ahead and the next poll shows every check passed
- **THEN** it prints `ci-wait: rate limited, waiting until <time>` to stderr and the exit code is 0

#### Scenario: Rate limit resets after the timeout
- **WHEN** the poll fails with `API rate limit exceeded` and the reset is later than `CI_WAIT_TIMEOUT` allows
- **THEN** it exits 1 at the timeout with `timed out after <N>s (rate limited until <time>)` on stderr

#### Scenario: Limit persists after the reported reset
- **WHEN** every poll fails with `API rate limit exceeded` and the reported reset is already in the past
- **THEN** it polls every `CI_WAIT_INTERVAL` seconds and exits 1 at `CI_WAIT_TIMEOUT` with `timed out after <N>s (still rate limited after the reported reset <time>)`

#### Scenario: Limit clears before the reported reset
- **WHEN** the reported reset is later than `CI_WAIT_TIMEOUT` allows, and the poll after `CI_WAIT_LIMIT_RECHECK` seconds shows every check passed
- **THEN** the exit code is 0

#### Scenario: Rate limited at the timeout after reading checks
- **WHEN** a poll returned a pending check and every later poll is rate limited until the timeout
- **THEN** it prints that check as `<name>: pending` and exits 1 with the timed-out line

#### Scenario: Non-numeric setting
- **WHEN** `CI_WAIT_TIMEOUT` is `1m`
- **THEN** it exits 2 naming `CI_WAIT_TIMEOUT` and polls nothing

#### Scenario: Secondary rate limit
- **WHEN** the poll fails with `secondary rate limit` once
- **THEN** it waits `CI_WAIT_SECONDARY_WAIT` seconds and polls again, or exits 1 with the timed-out line when that passes the timeout

#### Scenario: Rate-limit lookup fails
- **WHEN** the poll fails with a rate limit and `gh api rate_limit` also fails
- **THEN** it exits 2 with both errors on stderr

#### Scenario: Other gh error
- **WHEN** the poll fails with any other error
- **THEN** gh's error is printed and the exit code is 2
