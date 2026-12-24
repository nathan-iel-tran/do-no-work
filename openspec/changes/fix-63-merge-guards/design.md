## Merge routes
A session can reach a merge four ways. Each is either the gated `gh pr merge` or denied.

| Route | Before | After |
|---|---|---|
| `gh pr merge` (flags allowed before `merge`) | `gate-self-merge` | `gate-self-merge`, with the provenance rules below |
| `gh api graphql` with `mergePullRequest`, `mergeBranch`, `enablePullRequestAutoMerge` | deny | deny |
| `gh api graphql` with `enqueuePullRequest` | passed | deny |
| `gh api graphql` through a full URL, or a query the hook cannot read | passed | URL form is treated as `graphql`; an unreadable query asks |
| `gh api -X PUT repos/<r>/pulls/<n>/merge` | deny, except with a query string or trailing slash | deny for every spelling |

Why deny and not "route through the gate": the GraphQL mutations take a node id and an optional `expectedHeadOid`, so they could carry a head pin, but `gh pr merge` already does everything they do (including enqueueing on a queue repo) and the gate reads its command line. One gated route is easier to hold than four. A deny names the route to use.

A query the hook cannot read is one that comes from `--input`, from a `-f`/`-F`/`--field` value starting with `@`, or from a shell expansion (`$(`, `${`, a backtick, or a `query=` value that starts with `$`). It asks. A plain `$name` inside a query is left alone, because GraphQL variables look the same and a prompt on `query($n: Int!)` would be toil. A shell variable that holds a whole mutation, set in an earlier segment, is a documented limit of `push-guard`, as before.

## `gate-self-merge`: who applied REVIEWED
The label's actor comes from `gh api repos/<repo>/issues/<n>/events` (all pages): the newest event whose label is `REVIEWED` (case-insensitive). GitHub writes the actor, so the session cannot choose it, but the session's `gh` is the owner's login: owner and session look the same. That decides the design. The owner's login is never trusted on its own.

Rows apply in order, after the existing label, no-checks, red and pending rows (1 to 4).

| # | Newest `REVIEWED` event | `needs-human` now | Result |
|---|---|---|---|
| 5 | none, not `labeled` (the newest is `unlabeled`), or the events call or its parse fails | any | ask `reviewed-provenance` |
| 6 | `labeled` by a login or type that is neither the CI bot nor the `gh api user` login | any | ask `reviewed-actor` |
| 7 | CI bot, created at or after the earliest start of any check on the head | no | allow `REVIEWED + CI green` |
| 8 | the owner login (type `User`); or the CI bot on a PR that carries `needs-human`; or the CI bot with a label created before the earliest check start on the head | any | the head-bound rules: ask `no-head-bound-review` unless they hold, else allow |

Head-bound rules (row 8), the feat-59 rules for every repo: the PR is named by a literal number; the merge segment has exactly one `--match-head-commit <full head sha>` and no `--auto`; the newest `independent-review` status on the head is `success`, created by the `gh api user` login with type `User`, and its description is `independent reviewer PASS on <first 12 of the head> by <reviewer id>`.

Decisions:
- History, not labels. Row 8 follows who applied `REVIEWED`, so a session that removes `needs-human` and labels `REVIEWED` itself lands on row 8 exactly as before. Adding `needs-human` to unlock the grant (#139) buys nothing: the grant path needs the status in every case.
- The CI bot's label is bound to the head by time. `REVIEWED` carries no commit, but every check on a new head starts after the push that made it, so a label older than the earliest check start was applied for an earlier head. `claude-review` also strips the label on a push; this closes the window if that strip is late or fails. Such a label is not refused outright: it falls to row 8, where a review of this exact head (the status) is the proof. A re-run of every check on one head can make a good label look stale; that costs a `review-pass`, never an unreviewed merge. A head with no timestamped check counts as stale.
- The owner login's label is bound to the head by the status instead: a status exists per commit, so a label added before the head moved does not help without a review of the new head. The label need not come after the status.
- The CI bot is `github-actions[bot]`, which is whoever runs a workflow with `GITHUB_TOKEN` in that repo, `claude-review` among them. A PR that edits its own review workflow could label itself. The review policy puts those files on the human floor (the PR is `needs-human`), which lands on row 8. That is a remaining trust, not closed here.
- Every new denial is an `ask`, never an allow. A `gh` or `jq` failure asks.
- The bot path makes no `gh api user` call and no status call, so the common CI-reviewed merge costs one more API call (the events list).

## `review-pass`
`review-pass <owner/repo> <pr> <sha> <verdict-file> <reviewer-agent-id>`. Order: usage, verdict, head line, head, then comment, then status.
- The last line that starts with `Reviewed head` must be exactly `Reviewed head: <sha>`. A verdict written for another head, or with no head line, is refused with exit 1 and nothing posted. This is what stops one passing file being replayed on a later head: before, `<sha>` was checked against the PR but never against the file.
- The agent id must match `[A-Za-z0-9_-]{6,64}`, else exit 2. It goes into the comment's first line and the status description.
- The status description is `independent reviewer PASS on <sha12> by <id>`. The gate reads it, so a status posted by hand without the id, or by an older `review-pass`, no longer satisfies the gate.

What it still cannot prove: that a reviewer agent ran. The id comes from the caller and cannot be checked; the head line is text the reviewer card asks for and a session can type; the status is created by the login the gate trusts, which is the session's own. A session that wants to forge a review can still run `review-pass` on invented input or call the statuses API (`autonomy-gate` asks on that, a tripwire and not a boundary). What changed: a forgery now has to name a head and an id, so it leaves a record to check afterwards (the id against the session's subagent transcripts), and a real verdict cannot be reused on another head.

## Merge queue
The queue requires only `test (ubuntu-latest)`, `test (macos-latest)`, `gitleaks` and `public-safety`. This change does not touch the ruleset. Client-side denial covers sessions that run through the hooks; a queue-side required check is the only thing that covers a caller outside them. The checks to add are in the PR, with the caveat that checks the queue requires must also report for a `merge_group` event.
