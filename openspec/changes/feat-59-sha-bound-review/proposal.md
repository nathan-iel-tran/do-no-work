## Why
`REVIEWED` is a bare label: it is bound to no commit and no reviewer, and the ruleset requires 0 approving reviews, so nothing on GitHub shows an independent reviewer passed the final head. This change binds the needs-human review to the head sha: a `needs-human` PR in this repo merges only with an owner-created `independent-review` status on the current head and a merge pinned to that head.

## What Changes
- New `bin/review-pass <owner/repo> <pr> <sha> <verdict-file>`: refuses unless the verdict file's last `VERDICT` line is exactly `VERDICT: PASS` and `<sha>` is the PR's current head; then comments the verdict on the PR and posts a `success` commit status `independent-review` on `<sha>`. It never posts a failure.
- `gate-self-merge`, for a `nathan-iel-tran/do-no-work` PR labelled `needs-human`: on top of `REVIEWED` and all checks green, it requires an owner-created `independent-review` success status on the current head, exactly one `--match-head-commit <head>` and no `--auto`. Otherwise it asks. A red check, required or not, still asks as before.
- `gate-self-merge` also matches `gh pr <flags> merge`, and its settings `if` filter is `Bash(gh pr:*)`.
- `autonomy-gate` asks on a direct `gh api` write to a `statuses/` path, after every deny.
- A PR without `needs-human`, and every other repo, behave as before. Any `gh` or `jq` failure asks.

## Impact
- Guard-hook change (`gate-self-merge`, `autonomy-gate`): `dnw-apply` alerts the owner. The gate only gets stricter: no case that asked now allows.
- `review-pass` gives the main session power to post a commit status and a PR comment; the status only ever says success.
