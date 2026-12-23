## Decision table: `gate-self-merge`

Rows apply in order. Only a `*/do-no-work` repo reaches the independent-review rows; its existing rows are unchanged and run first.

| # | Repo | REVIEWED | Checks | Independent-review status on current head | Required contexts (ruleset) | Required checks | Result |
|---|---|---|---|---|---|---|---|
| 1 | any | no | any | any | any | any | ask `not-reviewed` |
| 2 | any | yes | none | any | any | any | ask `no-checks` |
| 3 | any | yes | all green | any | any | any | allow (as today) |
| 4 | not do-no-work | yes | red or pending | any | not read | not read | ask `failing-checks` / `pending-checks` |
| 5 | do-no-work | yes | red or pending | gh error or absent or not success or on another sha | any | any | ask `failing-checks` / `pending-checks` |
| 5b | do-no-work | yes | red or pending | success on head | PR base is not `main` or unknown | any | ask (original reason) |
| 6 | do-no-work | yes | red or pending | success on head | gh or jq error, or empty | any | ask (original reason) |
| 7 | do-no-work | yes | red or pending | success on head | non-empty | any required context red, pending or absent | ask (original reason) |
| 8 | do-no-work | yes | red or pending | success on head | non-empty | all green | allow `independent review` |

- Non-required red or pending checks (for example `claude-review` on a T2 PR) reach row 8 and do not ask.
- A required context counts as green on `success`, `skipped` or `neutral` once completed.
- The status is read from `gh api repos/<repo>/commits/<head-sha>/status` with the head sha from `gh pr view --json headRefOid`, so a status on any other commit never counts. A check run named `independent-review` is not a status and never counts.
- Required contexts come from the `required_status_checks` rule in `gh api repos/<repo>/rules/branches/<base>`, read only when the PR's `baseRefName` is `main`, not a hard-coded list.
- Every denial on the new path is an `ask` with the original reason, never an allow: failures cannot widen what is allowed.
- The merge itself is not pinned to the sha by the gate; the main session passes `--match-head-commit <sha>` so a push between the check and the merge fails the merge.

## `review-pass`
Order: validate args, verdict, head sha, then comment, then status. The comment goes first so a posted status always has a trace. It posts only success, so a missing status means unreviewed.
