## MODIFIED Requirements

### Requirement: Waiting for CI
`ci-wait <pr-number> [-R owner/repo]` SHALL poll the PR's checks with `gh pr view --json statusCheckRollup`, print one line `<name>: <result>` per check (`pending` while unfinished), and exit 0 only when at least one check exists, all have finished, and each concluded `success`, `skipped` or `neutral`. It SHALL exit 1 when a finished check has any other conclusion, when no check has appeared after `CI_WAIT_EMPTY_GRACE` seconds (default 60; it prints `no checks reported after <N>s` to stderr), and when checks are still pending after `CI_WAIT_TIMEOUT` seconds (default 1200, lowered to 270 for a foreground call by the Foreground wait cap requirement; it prints the current results and `timed out after <N>s`). It SHALL poll every `CI_WAIT_INTERVAL` seconds (default 15). A missing or non-numeric PR number, an unknown flag, a `CI_WAIT_*` value that is not a whole number of seconds (it names the variable), a missing `gh` or `jq`, or a failed fetch SHALL exit 2, except a fetch that fails with a GitHub rate limit. On `API rate limit exceeded` or `API rate limit already exceeded` it SHALL read `.resources.graphql.reset` from `gh api rate_limit`, print `ci-wait: rate limited, waiting until <UTC time>` to stderr, wait until that reset, but at least `CI_WAIT_INTERVAL` seconds and at most `CI_WAIT_LIMIT_RECHECK` seconds (default 60), and poll again, where `<UTC time>` is the time of that next poll; on `secondary rate limit` it SHALL print the same line and wait `CI_WAIT_SECONDARY_WAIT` seconds (default 60, a test hook) first. The reported reset is advisory: while polls stay rate limited it SHALL keep waiting and polling, whether or not the reset has passed. It SHALL never sleep past `CI_WAIT_TIMEOUT`, between plain polls included: when a rate-limited poll comes at or after the timeout, or its wait would pass it, it SHALL wait only until the timeout, print the last check results it read (when it read any), print `timed out after <N>s (rate limited until <UTC time>)` to stderr, or `timed out after <N>s (still rate limited after the reported reset <UTC time>)` when the reported reset is not in the future, and exit 1. When `gh api rate_limit` itself fails, or its graphql reset is missing or not a whole number, it SHALL exit 2 printing the errors.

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

#### Scenario: Poll interval longer than the time left
- **WHEN** `CI_WAIT_INTERVAL` is larger than the time left before `CI_WAIT_TIMEOUT` and a check is still pending
- **THEN** it sleeps only until the timeout, then polls once more and exits 1 with `timed out after <N>s`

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

## ADDED Requirements

### Requirement: Foreground wait cap
`ci-wait` SHALL lower any `CI_WAIT_TIMEOUT` above 270 seconds, the default of 1200 included, to 270 unless `CI_WAIT_BACKGROUND=1` is set, and when it lowers it SHALL print `ci-wait: capped CI_WAIT_TIMEOUT at 270s for a foreground call; run it with run_in_background and CI_WAIT_BACKGROUND=1 to wait longer` to stderr. With `CI_WAIT_BACKGROUND=1` it SHALL keep the requested timeout. `CI_WAIT_BACKGROUND` unset or `0` SHALL mean foreground; any other value SHALL exit 2 naming the variable. A capped run that still has pending checks SHALL print the current results and `timed out after 270s` and exit 1, never 0. The cap SHALL change no other exit code or output.

#### Scenario: Default is capped
- **WHEN** `CI_WAIT_TIMEOUT` is unset and a check stays in progress
- **THEN** stderr carries the cap line and `timed out after 270s`, and the exit code is 1

#### Scenario: Large value is capped
- **WHEN** `CI_WAIT_TIMEOUT` is 900 and `CI_WAIT_BACKGROUND` is unset
- **THEN** the wait ends at 270 s with exit code 1

#### Scenario: Background keeps the long wait
- **WHEN** `CI_WAIT_BACKGROUND=1` and `CI_WAIT_TIMEOUT=900`
- **THEN** no cap line is printed and the wait runs to 900 s

#### Scenario: Timeout at or below the cap
- **WHEN** `CI_WAIT_TIMEOUT` is 270 or less
- **THEN** no cap line is printed and the timeout is unchanged

#### Scenario: Capped run is never a pass
- **WHEN** a capped run reaches 270 s with a check still pending
- **THEN** the exit code is 1

#### Scenario: Invalid background value
- **WHEN** `CI_WAIT_BACKGROUND=yes`
- **THEN** it exits 2 naming `CI_WAIT_BACKGROUND` and polls nothing
