## ADDED Requirements

### Requirement: Merge routes other than gh pr merge
`push-guard` SHALL report `MAIN`, which `autonomy-gate` answers with `deny`, for a `gh api` call to the GraphQL endpoint whose arguments name `mergePullRequest`, `mergeBranch`, `enablePullRequestAutoMerge` or `enqueuePullRequest`, and for a mutating `gh api` call to `pulls/<n>/merge`, `merges` or `pulls/<n>/update-branch`. It SHALL read the endpoint after removing a leading scheme (any case) and host, a `?query` string, a `#fragment`, percent-encoding, repeated and trailing slashes and `.` and `..` segments (a leading `..` is dropped, as at a root), and after lower-casing, so `https://api.github.com/graphql`, `HTTPS://api.github.com/graphql`, `graphql#x`, `gra%70hql`, `x/../graphql`, `../graphql` and `repos/o/r/pulls/5/merge/` count as those endpoints. It SHALL read a short-flag cluster such as `-iX PUT` or `-if key=value` as the method or field it carries. It SHALL report `ASK` for a `gh api` call it cannot read: no endpoint, more than one positional word (an unquoted redirection and its operand, such as `2>/dev/null`, `> file`, `< file`, `<<EOF` or `<<< x`, and an unquoted `# comment`, are not words; a quoted `>` is), a segment cut at an unquoted backtick or ending in `$` because an unquoted `$(` split the command, or an endpoint word holding `*`, `?` or `[` and no `=`; this `ASK` SHALL NOT replace a `MAIN` found in the same command, so `gh api graphql -f query='<enqueue mutation>' -f id=$(gh pr view 5 --json id -q .id)` and `gh api -X PUT repos/o/r/pulls/5/merge -f sha=$(git rev-parse HEAD)` still deny. It SHALL report `ASK` for a GraphQL call whose query it cannot read: `--input`; a `-f`, `-F` or `--field` value starting with `@`; no non-empty `query` field; or a shell expansion anywhere in the command (an unquoted or double-quoted backtick, `$(`, `${`, `$'`, a `$` followed by a name or a special parameter, or an unquoted `{`, `*`, `?` or `[`), which can build a mutation name the hook cannot see. A `$` inside single quotes, or escaped, is a GraphQL variable and SHALL NOT ask. A plain GraphQL query and a GraphQL mutation that merges nothing SHALL be left to the other rules.

#### Scenario: Enqueue through GraphQL
- **WHEN** the command is `gh api graphql -f query='mutation { enqueuePullRequest(input: {pullRequestId: "PR_x"}) { clientMutationId } }'`
- **THEN** `push-guard` reports `MAIN` and `autonomy-gate` answers `deny`

#### Scenario: Other merge mutations and spellings
- **WHEN** the command is a `gh api graphql` call naming `mergePullRequest`, `mergeBranch` or `enablePullRequestAutoMerge`, with the endpoint `graphql`, `/graphql`, `https://api.github.com/graphql`, `HTTPS://api.github.com/graphql`, `graphql#x`, `gra%70hql`, `x/../graphql` or `../graphql`
- **THEN** the answer is `deny`

#### Scenario: REST merge
- **WHEN** the command is `gh api -X PUT repos/o/r/pulls/5/merge`, the same with `?merge_method=squash`, `#x`, a trailing or doubled slash, `merg%65`, a `.` or `..` segment, a variable for the repo or the number (`repos/$REPO/pulls/$N/merge`), a full URL, or with `--method PUT`, or a `-f` field and no method
- **THEN** the answer is `deny`

#### Scenario: Endpoint the hook cannot read
- **WHEN** the command is `gh api $(echo graphql) -f query='<enqueue mutation>'`, the same with a backtick, `gh api $(echo repos/o/r/pulls/5/merge) -X PUT`, `gh api 'graph?ql' -f query=...`, `gh api graphq[l] -f query=...`, `gh api graph* -f query=...`, `gh api -f query=...`, or a merge endpoint whose method comes from a backtick, `$(...)`, `$M` or `{-X,PUT}`
- **THEN** the answer is `ask`, and `gh api repos/o/r/pulls?per_page=100`, `gh api repos/{owner}/{repo}/pulls`, `gh api -i repos/o/r/pulls/5/merge`, a read with `-H` and `--jq`, and a read or a write whose only extra words are redirections (`--jq .title 2>/dev/null`, `> out.json`, `--input - <<'EOF'`) make no decision, and a merge route written with redirections (`-X PUT repos/o/r/pulls/5/merge >/dev/null 2>&1`, `> /dev/null repos/o/r/pulls/5/merge -X PUT`, `2> /dev/null`, `< body.json`, `2>&1`, `&>/dev/null` or `>&file` before the method, a field or the endpoint, a redirection between the method and the endpoint, a trailing comment) still denies, while `{-X,PUT}` or `$M` next to a `>` inside a `--jq` value asks

#### Scenario: Method in a short-flag cluster
- **WHEN** the command is `gh api repos/o/r/pulls/5/merge -iX PUT`, `gh api -iX PUT repos/o/r/pulls/5/merge`, `-iXPUT` or `-if merge_method=squash`
- **THEN** the answer is `deny`

#### Scenario: Query the hook cannot read
- **WHEN** the command is `gh api graphql --input q.json`, `gh api graphql -F query=@q.graphql`, `gh api graphql -f query="$(cat q.graphql)"`, `gh api graphql -f query="$Q"`, `A=enqueuePullRequest; gh api graphql -f query="mutation { $A(input: {}) }"`, `F='query=...'; gh api graphql -f "$F"`, an ANSI-C quoted `$'...'` name, a name built by brace expansion (`"enq"{ueue,ueue}"PullRequest"`), an unquoted glob, or a call with no `query` field
- **THEN** the answer is `ask`

#### Scenario: Reads and unrelated mutations
- **WHEN** the command is `gh api graphql -f query='query($n: Int!) { viewer { login } }' -F n=1`, `gh api repos/o/r/pulls/5/merge` with no method and no field, or a GraphQL `addComment` mutation
- **THEN** no decision is made

### Requirement: REVIEWED must come from CI or be backed by a review of the head
After its label, check and pending rules, `gate-self-merge` SHALL, for a repo of any name, read the newest `REVIEWED` label event of the PR (`gh api repos/<repo>/issues/<n>/events`, every page). If the call or its parsing fails, or the newest `REVIEWED` event is not `labeled`, or its actor is neither `github-actions[bot]` of type `Bot` nor the user `gh api user` returns (type `User`), the answer SHALL be `ask`. Otherwise it SHALL answer `allow` only when the merge is pinned and one of these holds. The merge is pinned when the PR is named by a literal number, and the merge segment has exactly one `--match-head-commit` naming the full current head and no `--auto`.
- The actor is `github-actions[bot]`, the PR has no `needs-human` label, and the event was created at or after the earliest start time of any check on the PR's current head. No status call is required.
- The newest `independent-review` status on the head is `success`, was created by the `gh api user` login with type `User`, and has the description `independent reviewer PASS on <first 12 characters of the head> by <reviewer id>`. This is the only path when the actor is the owner login, when the actor is `github-actions[bot]` on a PR that carries `needs-human`, and when the actor is `github-actions[bot]` with an event created before the earliest check start on the head or with no timestamped check on the head.

An unpinned merge SHALL ask even when the label is the CI bot's, because the decision is made before the command runs and a chained `git push` would otherwise move the head under a label given to an earlier one. The decision SHALL read who applied the label and not whether `needs-human` was removed since, so removing that label and adding `REVIEWED` gains nothing. Any `gh` or `jq` failure on this path SHALL ask.

#### Scenario: Label applied by CI after the head's checks started
- **WHEN** `github-actions[bot]` applied `REVIEWED` after the earliest check on the head started, the PR has no `needs-human`, every check is green and the merge pins the head
- **THEN** the answer is `allow` with the reason `PR #7 REVIEWED + CI green` and no status or user lookup is made

#### Scenario: CI label, merge not pinned
- **WHEN** the same PR is merged without `--match-head-commit`, with a pin of another head, with `--auto`, with two pins, with the pin in an earlier command, or in a command that also runs `git push`
- **THEN** the answer is `ask` with a reason that the merge must pin the head

#### Scenario: Stale CI label
- **WHEN** the bot's `REVIEWED` event is older than the earliest check on the current head (the head moved after the label) and no matching `independent-review` status and pin exist
- **THEN** the answer is `ask` with a reason that the label is older than the head's checks

#### Scenario: Stale CI label, head reviewed independently
- **WHEN** the bot's `REVIEWED` event is older than the earliest check on the current head, the head carries a matching owner-created `independent-review` success, and the merge pins that head
- **THEN** the answer is `allow` with the reason `PR #7 REVIEWED + independent review bound to its head + CI green`

#### Scenario: Owner login without a review of the head
- **WHEN** the owner login applied `REVIEWED`, every check is green and there is no matching `independent-review` status on the head
- **THEN** the answer is `ask` with `no-head-bound-review`, in do-no-work and in every other repo

#### Scenario: Owner login with a review of the head
- **WHEN** the owner login applied `REVIEWED`, the head carries an owner-created `independent-review` success with the description form above, and the merge pins exactly that head
- **THEN** the answer is `allow` with the reason `PR #7 REVIEWED + independent review bound to its head + CI green`

#### Scenario: needs-human removed before labelling
- **WHEN** a session removes `needs-human`, adds `REVIEWED` itself in a repo other than do-no-work, and no status exists
- **THEN** the answer is `ask`

#### Scenario: Label from another actor or none
- **WHEN** the newest `REVIEWED` event was made by another user, another bot or an app, or is `unlabeled`, or no event exists, or the events call fails
- **THEN** the answer is `ask`, even when a valid status exists

#### Scenario: Status from an older review-pass
- **WHEN** the newest `independent-review` status is an owner-created success whose description has no reviewer id
- **THEN** the answer is `ask`

## MODIFIED Requirements

### Requirement: Merge gate
`gate-self-merge` SHALL act only on commands containing `gh pr merge`. It SHALL resolve the target repo as the `-R`/`--repo` value when given; otherwise from the GitHub `origin` remote of the directory named by the single `cd` before the merge (relative to the hook's `cwd`, `~` expanded), or of the hook's `cwd` when there is no such `cd`. Every `gh` call it makes SHALL pass `-R` with that repo. It SHALL answer `allow` only when the command holds exactly one `gh pr merge`, the repo resolves, the command resolves to one PR (a literal number, or a branch or URL it can resolve with `gh pr view`), the PR carries the `REVIEWED` label, the latest run of each check name has finished without failure (`FAILURE`, `CANCELLED`, `TIMED_OUT`, `STARTUP_FAILURE`, `ERROR`, `ACTION_REQUIRED`) and without pending, and the label passes "REVIEWED must come from CI or be backed by a review of the head". In every other case it SHALL answer `ask` with the reason, including when there is no `-R` and more than one `cd` or a `pushd` precedes the merge, when the repo cannot be resolved, when the PR has no checks at all, or when `gh` or `jq` fails.

#### Scenario: Reviewed and green
- **WHEN** the command is `gh pr merge 5 -R o/r --squash --match-head-commit <head>`, PR 5 has the `REVIEWED` label applied by `github-actions[bot]` after the earliest check on the head started, and one successful check
- **THEN** the answer is `allow` with the reason `PR #5 REVIEWED + CI green`

#### Scenario: Not reviewed, red, pending or no checks
- **WHEN** PR 5 lacks the label, or has a failing check, or has a pending check, or has no checks
- **THEN** the answer is `ask` with the matching reason (`lacks REVIEWED label`, `failing check(s)`, `pending check(s); wait for CI`, `no CI checks`)

#### Scenario: Superseded cancelled run
- **WHEN** a check name has an earlier `CANCELLED` run and a later `SUCCESS` run
- **THEN** only the later run counts and the gate can allow

#### Scenario: Repo from cd or cwd
- **WHEN** the command is `cd <repo> && gh pr merge 5 --squash --match-head-commit <head>`, or the same without `cd` with the hook `cwd` inside a repo whose `origin` is `github.com/o/r`, and PR 5 is REVIEWED by CI and green
- **THEN** `gh` is called with `-R o/r` and the answer is `allow`

#### Scenario: Chained, ambiguous or unresolvable merge
- **WHEN** the command is `gh pr merge 5 && gh pr merge 6`, or `cd a && cd b && gh pr merge 5`, or `cd /not-a-repo && gh pr merge 5`
- **THEN** the answer is `ask` and `gh` is not called

#### Scenario: Not a merge
- **WHEN** the command is `gh pr view 5`
- **THEN** the hook makes no decision
