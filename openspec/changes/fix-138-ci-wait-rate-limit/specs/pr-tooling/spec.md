## MODIFIED Requirements

### Requirement: Waiting for CI
`ci-wait <pr-number> [-R owner/repo]` SHALL poll the PR's checks with `gh pr view --json statusCheckRollup`, print one line `<name>: <result>` per check (`pending` while unfinished), and exit 0 only when at least one check exists, all have finished, and each concluded `success`, `skipped` or `neutral`. It SHALL exit 1 when a finished check has any other conclusion, when no check has appeared after `CI_WAIT_EMPTY_GRACE` seconds (default 60; it prints `no checks reported after <N>s` to stderr), and when checks are still pending after `CI_WAIT_TIMEOUT` seconds (default 1200; it prints the current results and `timed out after <N>s`). It SHALL poll every `CI_WAIT_INTERVAL` seconds (default 15). A missing or non-numeric PR number, an unknown flag, a missing `gh` or `jq`, or a failed fetch SHALL exit 2, except a fetch that fails with a GitHub rate limit. On `API rate limit exceeded` or `API rate limit already exceeded` it SHALL read `.resources.graphql.reset` from `gh api rate_limit`, print `ci-wait: rate limited, waiting until <UTC time>` to stderr, wait until that reset (at least `CI_WAIT_INTERVAL` seconds) and poll again; on `secondary rate limit` it SHALL print the same line and wait `CI_WAIT_SECONDARY_WAIT` seconds (default 60, a test hook) first. When the wait would pass `CI_WAIT_TIMEOUT` it SHALL wait until the timeout, print `timed out after <N>s (rate limited until <UTC time>)` to stderr and exit 1. When `gh api rate_limit` itself fails it SHALL exit 2 printing both errors.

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

#### Scenario: Secondary rate limit
- **WHEN** the poll fails with `secondary rate limit` once
- **THEN** it waits `CI_WAIT_SECONDARY_WAIT` seconds and polls again, or exits 1 with the timed-out line when that passes the timeout

#### Scenario: Rate-limit lookup fails
- **WHEN** the poll fails with a rate limit and `gh api rate_limit` also fails
- **THEN** it exits 2 with both errors on stderr

#### Scenario: Other gh error
- **WHEN** the poll fails with any other error
- **THEN** gh's error is printed and the exit code is 2
