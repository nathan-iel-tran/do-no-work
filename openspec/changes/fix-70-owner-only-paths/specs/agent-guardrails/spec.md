## ADDED Requirements

### Requirement: Owner-only PRs
In `nathan-iel-tran/do-no-work`, `gate-self-merge` SHALL treat a PR as owner-only when any changed file path (or renamed-from path) matches a glob in `owner_only`, or its head branch matches a glob in `owner_only_branches`, both read case-insensitively from `.github/review-policy.json` on the repo's default branch. For an owner-only PR it SHALL answer `ask` to a `gh pr edit` command that adds the `REVIEWED` label, and to a `gh pr merge` unless the newest `REVIEWED` label event on the PR was `labeled` by the bot user `github-actions[bot]`. This extends the scope of the Merge gate requirement to `gh pr edit --add-label REVIEWED`, which is otherwise left undecided for PRs that are not owner-only. When the policy, the changed files, the head branch or the label events cannot be read or parsed it SHALL answer `ask`. The list SHALL NOT widen the `t2` list, which the review tiers keep unchanged.

A command that holds both a `gh pr merge` and a `gh pr edit` adding `REVIEWED` SHALL answer `ask`. A policy without the `owner_only` or `owner_only_branches` list SHALL answer `ask`.

#### Scenario: Ordinary team-script PR
- **WHEN** PR 161 changes only `bin/team-dispatch`, `bin/team-lib.sh`, docs, tests and changelog and carries `REVIEWED` with green checks
- **THEN** `gh pr merge 161` is allowed

#### Scenario: Workflow PR
- **WHEN** PR 160 changes `.github/workflows/ci.yml`, whoever labelled it
- **THEN** `gh pr edit 160 --add-label REVIEWED` is `ask`, and `gh pr merge 160` is `ask` unless `github-actions[bot]` applied the label

#### Scenario: Team-mechanic branch
- **WHEN** the PR head branch is `mechanic-fix-0a1b2c` or `role-triage`
- **THEN** the PR is owner-only whatever files it changes

#### Scenario: Unreadable list
- **WHEN** the policy file, the changed files or the label events cannot be read
- **THEN** the answer is `ask`
