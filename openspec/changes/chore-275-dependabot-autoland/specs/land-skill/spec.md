## ADDED Requirements

### Requirement: Dependabot action bumps tier auto
`land.sh check` SHALL NOT apply the workflow path's policy `owner_only` hold or the workflow-weakening rows to a workflow file when the PR is a Dependabot PR and the file's diff is a bump of third-party actions only. This requirement replaces, for the case it names, the veto on any `uses` change and the policy `owner_only` hold on a workflow path. A Dependabot PR is one whose author login is `app/dependabot` and that has between 1 and 99 commits, each with at least one author and every author login exactly `dependabot[bot]`, and whose commits, read from the pull request commits API, are all verified by GitHub, authored by `dependabot[bot]` and committed by `dependabot[bot]` or `web-flow`. The diff is a bump only when the parsed trees at the merge base and at the head are equal except for the value of `uses` in steps, where each changed value has the same `owner/action[/path]` before the `@` and a different ref, the action is not local (`./`), not a `docker://` image, and its name does not match gate, review, merge or guard or a review-gate word, and the file's status is `modified`. Every other file of the PR SHALL keep its tier, and the policy's `human_floor` SHALL still apply to the workflow path. A bump of a workflow file SHALL still need a full review verdict or `independent-review` status for the head, because the CI `REVIEWED` label is never counted for a workflow change.

#### Scenario: Version bump by Dependabot
- **WHEN** the author is `app/dependabot`, the only commit is authored by `dependabot[bot]` and the only change in `.github/workflows/ci.yml` is `taiki-e/install-action@2.91.11` to `@2.91.12`
- **THEN** the tier line is `auto` and the check prints NEEDS-REVIEW until a PASS verdict for the head is passed

#### Scenario: Spoofed author
- **WHEN** the PR author is not `app/dependabot`, or a commit has another author, a co-author, no author login, is not verified by GitHub, or has another committer
- **THEN** the workflow keeps its hold or veto tier

#### Scenario: Anything beyond the version
- **WHEN** the diff changes the action name, a local or gate action, a `with:` value, a `run:` line, a trigger or any other key, or adds, removes or renames the file
- **THEN** the workflow keeps its hold or veto tier

#### Scenario: Other files of the PR
- **WHEN** a Dependabot PR also changes a file whose path is veto or hold
- **THEN** the PR tier is that path's tier
