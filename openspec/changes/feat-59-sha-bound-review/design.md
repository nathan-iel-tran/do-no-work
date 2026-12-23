## Decision table: `gate-self-merge`

Rows apply in order. Only `nathan-iel-tran/do-no-work` reaches the independent-review rows; its existing rows are unchanged and run first. `-R` is read from the `gh pr merge` segment only.

| # | Repo | REVIEWED | Checks | PR named by | `--match-head-commit` = head | Latest `independent-review` on head | Base and ruleset | Required checks | Result |
|---|---|---|---|---|---|---|---|---|---|
| 1 | any | no | any | any | any | any | any | any | ask `not-reviewed` |
| 2 | any | yes | none | any | any | any | any | any | ask `no-checks` |
| 3 | any | yes | all green | any | any | any | any | any | allow (as today) |
| 4 | not do-no-work | yes | red or pending | any | not read | not read | not read | not read | ask `failing-checks` / `pending-checks` |
| 5 | do-no-work | yes | red or pending | URL or branch | any | any | any | any | ask (original reason) |
| 6 | do-no-work | yes | red or pending | number | missing, other or short sha | any | any | any | ask (original reason) |
| 7 | do-no-work | yes | red or pending | number | yes | absent, not success, other sha, not created by the `gh api user` login, creator not a User, or a later non-owner status | any | any | ask (original reason) |
| 8 | do-no-work | yes | red or pending | number | yes | owner success | base not main, gh or jq error, or no required contexts | any | ask (original reason) |
| 9 | do-no-work | yes | red or pending | number | yes | owner success | main, non-empty | any required context red, pending or absent | ask (original reason) |
| 10 | do-no-work | yes | red or pending | number | yes | owner success | main, non-empty | all green | allow `independent review` |

Decisions:
- Non-required red or pending checks (for example `claude-review` on a T2 PR) reach row 10 and do not ask.
- A required context counts as green on `success`, `skipped` or `neutral` once completed. Counting SKIPPED as green is an accepted risk: a PR could add `if: false` to a required job and have it skip. The independent diff reviewer must catch that.
- The status is read from `gh api repos/<repo>/commits/<head-sha>/statuses` (the list endpoint, which carries `creator`; the combined endpoint does not), newest first by id. Only the newest `independent-review` status counts, so any later status from anyone else makes the gate ask. A same-repo workflow with `statuses: write` runs as `github-actions[bot]` (type `Bot`) and cannot satisfy the creator check. A check run named `independent-review` is not a status and never counts.
- The expected creator is whoever `gh api user` returns at check time, so no login is stored in a tracked file.
- `autonomy-gate` asks on any direct `gh api` write to a `statuses/` path (rule `status-write`), so the main session cannot hand-post the status. `bin/review-pass` runs the call inside the script and is not seen by the hook; the owner approves or runs it.
- The repo is pinned to `nathan-iel-tran/do-no-work`, compared case-insensitively, so a fork or look-alike name never reaches the path.
- Required contexts come from the `required_status_checks` rule in `gh api repos/<repo>/rules/branches/<base>`, read only when the PR's `baseRefName` is `main`.
- The TOCTOU gap closes because the allow needs `--match-head-commit <sha the gate checked>` in the merge segment; a push after the check makes `gh pr merge` fail. Both `--match-head-commit <sha>` and `--match-head-commit=<sha>` are accepted.
- A URL or branch ref never takes the independent-review path: the repo the ref names could differ from `$repo`.
- Every denial on the new path is an `ask` with the original reason, never an allow: failures cannot widen what is allowed.

## `review-pass`
Order: validate args, verdict, head sha, then comment, then status. The comment goes first so a posted status always has a trace. It posts only success, so a missing status means unreviewed. The last line that starts with `VERDICT` must be exactly `VERDICT: PASS`; any other form refuses.
