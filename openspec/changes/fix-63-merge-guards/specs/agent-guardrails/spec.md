## ADDED Requirements

### Requirement: Merge routes other than gh pr merge
`push-guard` SHALL report `MAIN`, which `autonomy-gate` answers with `deny`, for a `gh api` call to the GraphQL endpoint whose arguments name `mergePullRequest`, `mergeBranch`, `enablePullRequestAutoMerge` or `enqueuePullRequest`, and for a mutating `gh api` call to `pulls/<n>/merge`, `merges` or `pulls/<n>/update-branch`. It SHALL read the endpoint after removing a leading scheme and host, a query string and trailing slashes, so `https://api.github.com/graphql`, `graphql?x=1` and `repos/o/r/pulls/5/merge/` count as those endpoints. It SHALL report `ASK` for a GraphQL call whose query it cannot read: `--input`, a `-f`, `-F` or `--field` value starting with `@`, a `$(`, `${` or backtick in the arguments, or a `query=` value starting with `$`. A plain GraphQL query and a GraphQL mutation that merges nothing SHALL be left to the other rules.

#### Scenario: Enqueue through GraphQL
- **WHEN** the command is `gh api graphql -f query='mutation { enqueuePullRequest(input: {pullRequestId: "PR_x"}) { clientMutationId } }'`
- **THEN** `push-guard` reports `MAIN` and `autonomy-gate` answers `deny`

#### Scenario: Other merge mutations and spellings
- **WHEN** the command is a `gh api graphql` call naming `mergePullRequest`, `mergeBranch` or `enablePullRequestAutoMerge`, with the endpoint `graphql`, `/graphql` or `https://api.github.com/graphql`
- **THEN** the answer is `deny`

#### Scenario: REST merge
- **WHEN** the command is `gh api -X PUT repos/o/r/pulls/5/merge`, the same with `?merge_method=squash`, with a trailing slash, with a full URL, or with `--method PUT`, or a `-f` field and no method
- **THEN** the answer is `deny`

#### Scenario: Query the hook cannot read
- **WHEN** the command is `gh api graphql --input q.json`, `gh api graphql -F query=@q.graphql`, `gh api graphql -f query="$(cat q.graphql)"` or `gh api graphql -f query="$Q"`
- **THEN** the answer is `ask`

#### Scenario: Reads and unrelated mutations
- **WHEN** the command is `gh api graphql -f query='query($n: Int!) { viewer { login } }' -F n=1`, `gh api repos/o/r/pulls/5/merge` with no method and no field, or a GraphQL `addComment` mutation
- **THEN** no decision is made

### Requirement: REVIEWED must come from CI or be backed by a review of the head
After its label, check and pending rules, `gate-self-merge` SHALL, for a repo of any name, read the newest `REVIEWED` label event of the PR (`gh api repos/<repo>/issues/<n>/events`, every page). If the call or its parsing fails, or the newest `REVIEWED` event is not `labeled`, or its actor is neither `github-actions[bot]` of type `Bot` nor the user `gh api user` returns (type `User`), the answer SHALL be `ask`. Otherwise it SHALL answer `allow` only when one of these holds:
- The actor is `github-actions[bot]`, the PR has no `needs-human` label, and the event was created at or after the earliest start time of any check on the PR's current head. No status call and no pin are required.
- The head-bound conditions hold: the PR is named by a literal number; the merge segment has exactly one `--match-head-commit` naming the full current head and no `--auto`; and the newest `independent-review` status on the head is `success`, was created by the `gh api user` login with type `User`, and has the description `independent reviewer PASS on <first 12 characters of the head> by <reviewer id>`. This is the only path when the actor is the owner login, when the actor is `github-actions[bot]` on a PR that carries `needs-human`, and when the actor is `github-actions[bot]` with an event created before the earliest check start on the head or with no timestamped check on the head.

The decision SHALL read who applied the label and not whether `needs-human` was removed since, so removing that label and adding `REVIEWED` gains nothing. Any `gh` or `jq` failure on this path SHALL ask.

#### Scenario: Label applied by CI after the head's checks started
- **WHEN** `github-actions[bot]` applied `REVIEWED` after the earliest check on the head started, the PR has no `needs-human`, and every check is green
- **THEN** the answer is `allow` with the reason `PR #7 REVIEWED + CI green` and no status or user lookup is made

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
