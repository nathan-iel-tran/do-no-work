## Decision table: `gate-self-merge`

Rows apply in order. Only `nathan-iel-tran/do-no-work` PRs labelled `needs-human` reach rows 6 to 9; rows 1 to 5 are the rule as it was before this change. `-R` is read from the `gh pr merge` segment only, and the command may carry flags between `gh pr` and `merge`.

| # | REVIEWED | Checks | Repo and label | PR named by | `--match-head-commit` | Newest `independent-review` on head | Result |
|---|---|---|---|---|---|---|---|
| 1 | no | any | any | any | any | any | ask `not-reviewed` |
| 2 | yes | none | any | any | any | any | ask `no-checks` |
| 3 | yes | any red (required or not) | any | any | any | any | ask `failing-checks` |
| 4 | yes | any pending | any | any | any | any | ask `pending-checks` |
| 5 | yes | all green | not do-no-work, or no `needs-human` | any | any | any | allow (as today) |
| 6 | yes | all green | do-no-work + `needs-human` | URL or branch | any | any | ask `no-head-bound-review` |
| 7 | yes | all green | do-no-work + `needs-human` | number | missing, other or short sha, repeated flag, or `--auto` in the segment | any | ask `no-head-bound-review` |
| 8 | yes | all green | do-no-work + `needs-human` | number | exactly one, equal to head | absent, not success, other sha, not created by the `gh api user` login, creator not a User, or a later non-owner status; or a `gh` or `jq` error | ask `no-head-bound-review` |
| 9 | yes | all green | do-no-work + `needs-human` | number | exactly one, equal to head | owner success | allow `independent review bound to its head` |

Decisions:
- Since fix-55 a policy-only `needs-human` PR gets a green `claude-review`, so a red check means real findings, coverage gaps or errors. The independent-review path therefore never overrides a red check, required or not, and does not read the branch ruleset.
- The head-bound review is an additional requirement on `needs-human` PRs, so the gate only gets stricter than before this change.
- The status is read from `gh api repos/<repo>/commits/<head-sha>/statuses` (the list endpoint, which carries `creator`; the combined endpoint does not), newest first by id. Only the newest `independent-review` status counts, so any later status from anyone else makes the gate ask. A same-repo workflow with `statuses: write` runs as `github-actions[bot]` (type `Bot`) and cannot satisfy the creator check. A check run named `independent-review` is not a status and never counts.
- The expected creator is whoever `gh api user` returns at check time, so no login is stored in a tracked file.
- Remaining trust: the main session posts the status only through `review-pass`, and only with a real independent reviewer's verdict. The `gh api user` check rules out bots, apps and other users; it does not stop the owner's own session from posting a status by hand. `autonomy-gate` asks on a direct `gh api` write to a `statuses/` path (rule `status-write`, matched after quotes are removed, with attached short flags), but that is a tripwire for a careless call, not a boundary: variables, `curl`, encoded commands and script files get past it. It runs after the push-guard verdict, so it never turns a deny into an ask.
- Remaining trust: removing `needs-human` with a separate `gh pr edit` before the merge drops the PR back to the normal `REVIEWED` plus green path. Label names are compared case-insensitively, as GitHub does.
- The repo is pinned to `nathan-iel-tran/do-no-work`, compared case-insensitively, so a fork or look-alike name never reaches the head-bound rules.
- The TOCTOU gap closes because the allow needs exactly one `--match-head-commit <sha the gate checked>` in the merge segment; a push after the check makes `gh pr merge` fail. Both `--match-head-commit <sha>` and `--match-head-commit=<sha>` are accepted. A repeated flag asks because the last one wins in the flag parser. `--auto` asks because it defers the merge to a later head, which the pin does not cover.
- The gate recognises `gh pr <flags> merge`, and the settings `if` filter is `Bash(gh pr:*)`, so `gh pr -R o/r merge 5` no longer skips the gate. The deny rules in `settings.example.json` (`Bash(gh pr merge:*)`) have the same prefix gap and are out of scope here.
- A URL or branch ref never satisfies the head-bound rules: the repo the ref names could differ from `$repo`.
- Every denial on the new path is an `ask`, never an allow: failures cannot widen what is allowed.

## `review-pass`
Order: validate args, verdict, head sha, then comment, then status. The comment goes first so a posted status always has a trace. It posts only success, so a missing status means unreviewed. The last line that starts with `VERDICT` must be exactly `VERDICT: PASS`; any other form refuses.
