## Merge routes
A session can reach a merge four ways. Each is either the gated `gh pr merge` or denied.

| Route | Before | After |
|---|---|---|
| `gh pr merge` (flags allowed before `merge`) | `gate-self-merge` | `gate-self-merge`, with the provenance and pin rules below |
| `gh api graphql` with `mergePullRequest`, `mergeBranch`, `enablePullRequestAutoMerge` | deny | deny |
| `gh api graphql` with `enqueuePullRequest` | passed | deny |
| `gh api graphql` through a full URL, a fragment, percent-encoding or dot segments, or a query the hook cannot read | passed | every spelling of the endpoint is treated as `graphql`; an unreadable query asks |
| `gh api -X PUT repos/<r>/pulls/<n>/merge` | deny, except with a query string or trailing slash | deny for every spelling |

Why deny and not "route through the gate": the GraphQL mutations take a node id and an optional `expectedHeadOid`, so they could carry a head pin, but `gh pr merge` already does everything they do (including enqueueing on a queue repo) and the gate reads its command line. One gated route is easier to hold than four. A deny names the route to use.

The endpoint is normalised before it is matched: scheme (any case) and host dropped, everything from `?` or `#` dropped, percent-decoded, leading slashes stripped, then `posixpath.normpath` as an absolute path (repeated slashes, `.`, `..`, trailing slash, and a leading `..` that has nothing to climb out of), then lower-cased.

A `gh api` call the hook cannot read asks, and the ask never replaces a deny: it is added to the verdict list and `MAIN` still outranks it (the first version of this rule returned early and turned `gh api graphql -f query='<enqueue>' -f id=$(gh pr view 5 --json id -q .id)` from a deny into a prompt). `split_segments` cuts a command at an unquoted `$(` or backtick and now says which character cut, so in `gh api $(echo graphql) -f query=...` the `gh` segment ends at `$` and the `-f` flags land in a segment that is never read as `gh`; a segment ending in `$`, one cut at a backtick, a `gh api` with no endpoint, and a `gh api` with more than one positional word (an unquoted `$M` or `{-X,PUT}` that supplies the method) all ask. `gh api` takes exactly one argument, so a second word is never a legitimate read. `gh_parse` also reads a cluster of short flags (`-iX PUT`, `-iXPUT`, `-if key=v`) as the method or field it carries, so those deny instead of asking. An unquoted `*`, `?` or `[` in the endpoint could expand to `graphql` from a file the session made, so it asks too, unless the word has an `=` (a `?k=v` query string, which no merge endpoint contains). Brace expansion in the endpoint needs no rule: `gh api` takes exactly one argument. A glob is judged on the word after shlex, whether or not it was quoted, so `gh api 'repos/o/r/pulls?'` asks; that is rare toil.

A query the hook cannot read asks. That is a call with `--input`, a `-f`/`-F`/`--field` value starting with `@`, no non-empty `query` field, or a shell expansion anywhere in the command segment. The expansion test is quote-aware, so a `$` inside single quotes or after a backslash is a GraphQL variable and is left alone, while an unquoted or double-quoted `$name`, `${`, `$(`, `$'` or backtick, and an unquoted `{`, `*`, `?` or `[` (brace expansion and globs), are expansions that could build a mutation name the hook cannot see (`A=enqueuePullRequest; gh api graphql -f query="mutation { $A(...) }"`, `-fquery="mutation { enq"{ueue,ueue}"PullRequest(...) }"`). A bare `{owner}` placeholder outside quotes asks too; quote it. A `gh api graphql` call that expands a variable for an unrelated field (`-F owner="$OWNER"`) also asks; that is toil taken on purpose, because the hook cannot tell which field a variable ends up in. A shell variable that holds a mutation and reaches `gh` through a script or file the hook does not read (`bash q.sh`) stays a documented limit of `push-guard`, as before.

## `gate-self-merge`: who applied REVIEWED
The label's actor comes from `gh api repos/<repo>/issues/<n>/events` (all pages): the newest event whose label is `REVIEWED` (case-insensitive). GitHub writes the actor, so the session cannot choose it, but the session's `gh` is the owner's login: owner and session look the same. That decides the design. The owner's login is never trusted on its own, which is the one place this departs from "accept the owner account".

Rows apply in order, after the existing label, no-checks, red and pending rows (1 to 4).

| # | Newest `REVIEWED` event | `needs-human` now | Result |
|---|---|---|---|
| 5 | none, not `labeled` (the newest is `unlabeled`), or the events call or its parse fails | any | ask `reviewed-provenance` |
| 6 | `labeled` by a login or type that is neither the CI bot nor the `gh api user` login | any | ask `reviewed-actor` |
| 7 | CI bot, created at or after the earliest start of any check on the head | no | allow `REVIEWED + CI green` if the merge is pinned, else ask `no-head-pin` |
| 8 | the owner login (type `User`); or the CI bot on a PR that carries `needs-human`; or the CI bot with a label created before the earliest check start on the head | any | the head-bound rules: ask `no-head-bound-review` unless they hold, else allow |

The pin: the PR is named by a literal number; the merge segment has exactly one `--match-head-commit <full head sha>` and no `--auto`. Head-bound rules (row 8) are the pin plus: the newest `independent-review` status on the head is `success`, created by the `gh api user` login with type `User`, and its description is `independent reviewer PASS on <first 12 of the head> by <reviewer id>`.

Decisions:
- The pin is required on row 7 too. The gate decides before the command runs, so `git push origin HEAD && gh pr merge 7 --squash` was judged against the head the CI label was given for and then merged a commit nobody reviewed. A real pin makes GitHub refuse the merge if the head moved. The check is textual, so the string inside a quoted `--body` value would satisfy it without taking effect; that gap was already in the head-bound rules and is not closed here. This changes the CI path for sessions: the merge command carries `--match-head-commit <head>` (the `post-pr-create` hint and the docs say so; the `autobuild` skill's merge step is owned elsewhere and listed as open in the PR).
- History, not labels. Row 8 follows who applied `REVIEWED`, so a session that removes `needs-human` and labels `REVIEWED` itself lands on row 8 exactly as before. Adding `needs-human` to unlock the grant (#139) buys nothing: the grant path needs the status in every case.
- The CI bot's label is bound to the head by time. `REVIEWED` carries no commit, but every check on a new head starts after the push that made it, so a label older than the earliest check start was applied for an earlier head. `claude-review` also strips the label on a push; this closes the window if that strip is late or fails. Such a label is not refused outright: it falls to row 8, where a review of this exact head (the status) is the proof. A re-run of every check on one head can make a good label look stale; that costs a `review-pass`, never an unreviewed merge. A head with no timestamped check counts as stale.
- The owner login's label is bound to the head by the status instead: a status exists per commit, so a label added before the head moved does not help without a review of the new head. The label need not come after the status.
- The CI bot is `github-actions[bot]`, which is whoever runs a workflow with `GITHUB_TOKEN` in that repo, `claude-review` among them. Row 7 reads the labels now on the PR, so a PR that rewrites its own review workflow can remove `needs-human` and apply `REVIEWED` as the bot, and row 7 allows it with a pin and nothing else. Row 8's `needs-human` clause does not stop that. It is a remaining trust, not closed here; the queue-side required checks listed below, and the review policy keeping workflow edits on the human floor, are the other layers.
- Every new denial is an `ask`, never an allow. A `gh` or `jq` failure asks.
- The bot path makes no `gh api user` call and no status call, so the common CI-reviewed merge costs one more API call (the events list).

Supersedes: `feat-59-sha-bound-review` requires the head-bound rules only for do-no-work `needs-human` PRs and says every other PR "SHALL be gated as before". This change moves the rules to every repo and every non-CI label, and adds the provenance read. It MODIFIES `Merge gate` on top of the text `merge-gate-resolve-cd` already carries. Archive order: `merge-gate-resolve-cd`, `feat-59-sha-bound-review`, then this change, so the last text to land is the one that holds.

## `review-pass`
`review-pass <owner/repo> <pr> <sha> <verdict-file> <reviewer-agent-id>`. Order: usage, verdict, head line, head, then comment, then status.
- The last line that starts with `Reviewed head` must be exactly `Reviewed head: <sha>`. A verdict file written for another head, or with no head line, is refused with exit 1 and nothing posted. That stops an unedited file from being replayed on a later head by accident; before, `<sha>` was checked against the PR but never against the file. A session can edit the line and replay, so this is a speed bump and not a boundary.
- The agent id must match `[A-Za-z0-9_-]{6,64}`, else exit 2. It goes into the comment's first line and the status description. Its shape is checked and nothing else.
- The status description is `independent reviewer PASS on <sha12> by <id>`. The gate reads it, so a status posted by hand without the id, or by an older `review-pass`, no longer satisfies the gate.

What it still cannot prove: that a reviewer agent ran. The id comes from the caller and cannot be checked; the head line is text the reviewer card asks for and a session can type or edit; the status is created by the login the gate trusts, which is the session's own. A session that wants to forge a review can still run `review-pass` on invented input or call the statuses API (`autonomy-gate` asks on that, a tripwire and not a boundary). What changed: a forgery now has to name a head and an id, so it leaves a record to check afterwards (the id against the session's subagent transcripts), and an unedited verdict file is refused on another head.

## Merge queue
The queue requires only `test (ubuntu-latest)`, `test (macos-latest)`, `gitleaks` and `public-safety`. This change does not touch the ruleset. Client-side denial covers sessions that run through the hooks; a queue-side required check is the only thing that covers a caller outside them. The checks to add are in the PR, with the caveat that checks the queue requires must also report for a `merge_group` event.
