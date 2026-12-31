## Why
When GitHub rate-limits the account, `ci-wait` prints the gh error and exits 2 ("failed to fetch checks"). Every agent's wait dies at once, and the agents re-call it straight away, which adds load while the limit is still on. Seen on 29 Dec 23:23-23:51Z ("API rate limit exceeded for user ID", 27 hits in the main session transcript across the fleet), in a secondary-limit window on 30 Dec 02:26-02:35Z, and in two manual land retries the owner relayed at 02:58Z and 03:00Z.

## What
- A rate-limited poll waits inside `CI_WAIT_TIMEOUT` instead of exiting 2.
- Primary limit (`API rate limit exceeded`): read `.resources.graphql.reset` from `gh api rate_limit` (that call does not count against the limit), print `ci-wait: rate limited, waiting until <UTC time>` to stderr, sleep until the reset, poll again.
- Secondary limit (`secondary rate limit`): GitHub says to wait at least a minute (https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api#exceeding-the-rate-limit); wait 60 s (`CI_WAIT_SECONDARY_WAIT`, for tests) and say so.
- When the wait would pass the timeout, sleep to the timeout and exit 1 with `ci-wait: timed out after <N>s (rate limited until <time>)`, the same contract as a normal timeout.
- The reset from `gh api rate_limit` is a hint only. On 30 Dec 12:56Z it reported 4992 of 5000 left and a reset at 13:55Z while calls were refused with a reset at 13:00:47Z, so it can be wrong both ways. `gh pr view` prints only the error message, not the refused response's headers, so the wait is bounded instead: under a primary limit it polls again at least every `CI_WAIT_LIMIT_RECHECK` seconds (default 60), keeps polling when the limit outlasts the reported reset, and never sleeps past `CI_WAIT_TIMEOUT`.
- A rate-limited timeout prints the last check results it read, as a normal timeout does.
- `CI_WAIT_*` values and the API's reset must be whole numbers; otherwise exit 2 naming the value.
- Any other gh error is unchanged. If `gh api rate_limit` fails, exit 2 with both errors.

## Impact
- Code: `bin/ci-wait`, `tests/ci_wait_test.sh`, `docs/scripts.md` (`ci-wait` Env lines), `changelog.d/fix-138.md`.
- Spec: `pr-tooling` "Waiting for CI".
- `land.sh` has the same die-on-rate-limit gap; not changed here.
