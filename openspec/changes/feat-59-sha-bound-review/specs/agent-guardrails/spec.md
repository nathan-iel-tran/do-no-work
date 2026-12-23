## ADDED Requirements

### Requirement: Merge gate honours an independent review on do-no-work
For a repo whose name is `do-no-work`, `gate-self-merge` SHALL answer `allow` for a PR that carries `REVIEWED` even when a check is failing or pending, provided all of these hold: the PR has at least one check; the combined commit status of the PR's current head sha has an `independent-review` status in state `success`; the PR's base branch is `main` and the required status check contexts read from `gh api repos/<repo>/rules/branches/<base>` are non-empty; and each required context has a finished check on the PR whose conclusion is `success`, `skipped` or `neutral`. A non-required check that is red or pending SHALL NOT cause an ask. If any `gh` or `jq` call on this path fails, the answer SHALL be the ask the existing rules give. For any other repo, behaviour SHALL be unchanged.

#### Scenario: Needs-human PR reviewed independently
- **WHEN** PR 5 of `o/do-no-work` has `REVIEWED`, a red `claude-review` check that is not required, green required checks, and an `independent-review` success status on its head
- **THEN** the answer is `allow` with the reason `PR #5 REVIEWED + independent review on <sha> + required checks green`

#### Scenario: Status on a different sha
- **WHEN** the `independent-review` success status is on an earlier commit and the head has none
- **THEN** the answer is `ask` with the reason `failing check(s)`

#### Scenario: Required check red or pending
- **WHEN** a required context is failing, pending or has no check
- **THEN** the answer is `ask`

#### Scenario: No REVIEWED label
- **WHEN** the PR lacks `REVIEWED`, whatever its statuses
- **THEN** the answer is `ask` with `lacks REVIEWED label`

#### Scenario: Ruleset unreadable
- **WHEN** the ruleset call fails or lists no required contexts
- **THEN** the answer is `ask`

#### Scenario: Base is not main
- **WHEN** the PR targets another branch
- **THEN** the answer is `ask`

#### Scenario: Other repo
- **WHEN** the repo is `o/r` and a check is red
- **THEN** the answer is `ask` and no ruleset or status call is made
