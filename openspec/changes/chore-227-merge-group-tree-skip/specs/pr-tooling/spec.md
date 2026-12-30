## ADDED Requirements

### Requirement: A merge group does not repeat the tests its tree already passed
`scripts/ci-tree-dedupe.sh record` SHALL, in a git checkout, print `record=true` and `tree=<git tree sha of HEAD>` only when `HEAD` is a merge commit and `scripts/ci-touched-suites.sh`, given `git diff --no-renames --name-only HEAD^1 HEAD`, prints `full`; otherwise it SHALL print `record=false` and a `reason`, and append the lines to `$GITHUB_OUTPUT` when that is set.

`scripts/ci-tree-dedupe.sh lookup <owner/repo> <tree> <workflow-file> <pr-number> <job-name>...` SHALL print `skip=true` only when the artifacts list for the name `tested-tree-<tree>` holds an unexpired artifact of a workflow run that is a `pull_request` run of `<workflow-file>` listing pull request `<pr-number>`, whose head repository is `<owner/repo>`, whose `head_sha` equals the current head sha of that pull request as read from `repos/<owner/repo>/pulls/<pr-number>`, and in whose latest attempt every `<job-name>` job concluded `success`. In every other case it SHALL print `skip=false` and a `reason`. A failed request, an empty or unreadable answer SHALL print `skip=false` and write a `::warning::`. It SHALL print both lines to `$GITHUB_OUTPUT` when set, exit 0 once decided and 2 for wrong arguments.

In `.github/workflows/ci.yml` the `dedupe` job SHALL also run on `merge_group` and run `lookup` for the group commit's tree with the names `test (ubuntu-latest)` and `test (macos-latest)`. On a `merge_group` event the `test (<os>)` job SHALL run when `dedupe` output `skip` is `true` and SHALL then succeed only when `dedupe` succeeded and `static` and `shard` were skipped, so both required checks still report. On a `pull_request` event of this repository, after `static` and every shard succeeded, one `test` matrix entry SHALL upload an artifact `tested-tree-<tree>` when `record` printed `record=true`.

#### Scenario: Group tree equals a tested pull request tree
- **WHEN** a merge group commit has the tree of a same-repository pull request run that ran the full suite and passed both test jobs
- **THEN** `static` and the shards are skipped and `test (ubuntu-latest)` and `test (macos-latest)` succeed

#### Scenario: Scoped pull request run
- **WHEN** the pull request diff makes `ci-touched-suites.sh` print a suite list
- **THEN** no artifact is recorded and the merge group runs the tests

#### Scenario: Fork pull request
- **WHEN** the artifact belongs to a run whose head repository is not this repository
- **THEN** it is ignored and the merge group runs the tests

#### Scenario: Run of an earlier commit
- **WHEN** the artifact belongs to a run whose `head_sha` is not the current head of the pull request
- **THEN** it is ignored and the merge group runs the tests

#### Scenario: API failure
- **WHEN** a request fails or its answer is unreadable
- **THEN** the script prints `skip=false` with a `::warning::` and the tests run
