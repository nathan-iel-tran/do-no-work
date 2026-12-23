## Why
`REVIEWED` is a bare label: it is bound to no commit and no reviewer, and the ruleset requires 0 approving reviews, so nothing on GitHub shows an independent reviewer passed the final head. Separately `gate-self-merge` asks on nearly every do-no-work merge (20 `failing-checks` and 19 `not-reviewed` asks in the guard log) because `claude-review` is red on T2 PRs, which the owner has already authorised merging after an independent review (grant of 17 Dec).

## What Changes
- New `bin/review-pass <owner/repo> <pr> <sha> <verdict-file>`: refuses unless the verdict file's last `VERDICT` line is PASS and `<sha>` is the PR's current head; then comments the verdict on the PR and posts a `success` commit status `independent-review` on `<sha>`. It never posts a failure.
- `gate-self-merge` for a `do-no-work` repo: a merge with `REVIEWED`, an `independent-review` success status on the PR's current head, and every required check from the `main` branch ruleset green is allowed even when a non-required check is red or pending.
- Every other case, and every other repo, behaves as before. Any `gh` or `jq` failure on the new path falls back to the existing ask.

## Impact
- Guard-hook change (`gate-self-merge`): `dnw-apply` alerts the owner. The allow set grows only for `*/do-no-work` PRs that carry a head-bound success status.
- `review-pass` gives the main session power to post a commit status and a PR comment; the status only ever says success.
