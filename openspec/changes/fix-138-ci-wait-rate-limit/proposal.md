## Why
When GitHub rate-limits the account, `ci-wait` prints the gh error and exits 2 ("failed to fetch checks"). Every agent's wait dies at once, and the agents re-call it straight away, which adds load while the limit is still on. Seen on 29 Dec 23:23-23:51Z ("API rate limit exceeded for user ID", 27 hits in the main session transcript across the fleet), in a secondary-limit window on 30 Dec 02:26-02:35Z, and in two manual land retries the owner relayed at 02:58Z and 03:00Z.

## What
- A rate-limited poll waits inside `CI_WAIT_TIMEOUT` instead of exiting 2.
- Primary limit (`API rate limit exceeded`): read `.resources.graphql.reset` from `gh api rate_limit` (that call does not count against the limit), print `ci-wait: rate limited, waiting until <UTC time>` to stderr, sleep until the reset, poll again.
- Secondary limit (`secondary rate limit`): GitHub says to wait at least a minute (https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api#exceeding-the-rate-limit); wait 60 s (`CI_WAIT_SECONDARY_WAIT`, for tests) and say so.
- When the wait would pass the timeout, sleep to the timeout and exit 1 with `ci-wait: timed out after <N>s (rate limited until <time>)`, the same contract as a normal timeout.
- Any other gh error is unchanged. If `gh api rate_limit` fails, exit 2 with both errors.

## Impact
- Code: `bin/ci-wait`, `tests/ci_wait_test.sh`, `docs/scripts.md` (`ci-wait` Env lines), `changelog.d/fix-138.md`.
- Spec: `pr-tooling` "Waiting for CI".
- `land.sh` has the same die-on-rate-limit gap; not changed here.
