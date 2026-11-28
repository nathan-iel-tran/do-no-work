## MODIFIED Requirements

### Requirement: Merge gate
`gate-self-merge` SHALL act only on commands containing `gh pr merge`. It SHALL resolve the target repo as the `-R`/`--repo` value when given; otherwise from the GitHub `origin` remote of the directory named by the single `cd` before the merge (relative to the hook's `cwd`, `~` expanded), or of the hook's `cwd` when there is no such `cd`. Every `gh` call it makes SHALL pass `-R` with that repo. It SHALL answer `allow` only when the command holds exactly one `gh pr merge`, the repo resolves, the command resolves to one PR (a literal number, or a branch or URL it can resolve with `gh pr view`), the PR carries the `REVIEWED` label, and the latest run of each check name has finished without failure (`FAILURE`, `CANCELLED`, `TIMED_OUT`, `STARTUP_FAILURE`, `ERROR`, `ACTION_REQUIRED`) and without pending. In every other case it SHALL answer `ask` with the reason, including when there is no `-R` and more than one `cd` or a `pushd` precedes the merge, when the repo cannot be resolved, when the PR has no checks at all, or when `gh` or `jq` fails.

#### Scenario: Reviewed and green
- **WHEN** the command is `gh pr merge 5 -R o/r --squash` and PR 5 has the `REVIEWED` label and one successful check
- **THEN** the answer is `allow` with the reason `PR #5 REVIEWED + CI green`

#### Scenario: Not reviewed, red, pending or no checks
- **WHEN** PR 5 lacks the label, or has a failing check, or has a pending check, or has no checks
- **THEN** the answer is `ask` with the matching reason (`lacks REVIEWED label`, `failing check(s)`, `pending check(s); wait for CI`, `no CI checks`)

#### Scenario: Superseded cancelled run
- **WHEN** a check name has an earlier `CANCELLED` run and a later `SUCCESS` run
- **THEN** only the later run counts and the gate can allow

#### Scenario: Repo from cd or cwd
- **WHEN** the command is `cd <repo> && gh pr merge 5 --squash`, or `gh pr merge 5` with the hook `cwd` inside a repo whose `origin` is `github.com/o/r`, and PR 5 is REVIEWED and green
- **THEN** `gh` is called with `-R o/r` and the answer is `allow`

#### Scenario: Chained, ambiguous or unresolvable merge
- **WHEN** the command is `gh pr merge 5 && gh pr merge 6`, or `cd a && cd b && gh pr merge 5`, or `cd /not-a-repo && gh pr merge 5`
- **THEN** the answer is `ask` and `gh` is not called

#### Scenario: Not a merge
- **WHEN** the command is `gh pr view 5`
- **THEN** the hook makes no decision
