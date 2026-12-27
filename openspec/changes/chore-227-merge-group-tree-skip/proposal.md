## Why

A merge group repeats the full suite on a commit whose tree often equals one a pull request run already tested. Measured on 27 Dec: merge_group push to required green p50 417 s, p90 1728 s (15 runs); queue to merged p50 646 s, p90 2572 s (40 PRs, 25-27 Dec). In 17 of the last 36 merge groups (47%) the group base equalled the main tip at the PR's last green run, so the trees match; that is an estimate from base SHAs, not measured trees.

- A pull request run that ran the full suite on both OSes records the tested git tree as an artifact named `tested-tree-<tree sha>`.
- A merge group run looks that artifact up for its own commit's tree and, on a verified hit, skips `static` and the shards.

## What Changes

- `scripts/ci-tree-dedupe.sh record`: prints `record=true` and `tree=<sha>` only when the checkout is a merge commit and `scripts/ci-touched-suites.sh` prints `full` for the `HEAD^1..HEAD` diff (a scoped macOS pass must not stand in for the full macOS run).
- `scripts/ci-tree-dedupe.sh lookup <owner/repo> <tree> <workflow-file> <pr-number> <job-name>...`: prints `skip=true` only for an unexpired artifact `tested-tree-<tree>` of a `pull_request` run of the workflow for the pull request in the merge group (a branch's run cannot vouch for another pull request's tree) whose head repository is this repository, whose `head_sha` is the pull request's current head sha (a replaced commit cannot vouch for the tree) and whose named jobs all concluded `success`. Anything else, an API failure included, prints `skip=false` (a failure also writes a `::warning::`).
- `.github/workflows/ci.yml`: `dedupe` also runs on `merge_group`; `test (<os>)` runs on a merge group skipped by the tree match and succeeds, so both required checks still report; on a pull request the ubuntu `test` entry uploads the artifact after the shards passed.
- `docs/scripts.md`, `docs/config.md`, `tests/ci_workflow_test.sh`, a new `tests/ci_tree_dedupe_test.sh`.

## Impact

Required checks keep their names. Push-to-main dedupe is unchanged: the skipped merge group still has both `test` jobs green. Fork pull request runs never count. A group of several PRs, or a base that moved, has another tree and runs the tests as before.
