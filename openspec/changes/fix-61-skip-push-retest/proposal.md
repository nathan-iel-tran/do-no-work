## Why

fix-61, from the 24 Dec 2026 CI speed audit of the week 17 to 24 Dec:

- Every merge goes through the merge queue, so the commit that lands on `main` is the merge group's head commit, and `ci.yml` has already run all five jobs on that exact SHA. The push-to-`main` run then runs them again: 60 push runs cost 1,104 job-minutes in 7 days (14.5% of do-no-work CI). 3 of 3 merge groups checked (`ea89e8d`, `27c06c8`, `baf5b28`) have a push run on the identical SHA.
- The duplicate takes a Mini slot. On 24 Dec 00:17 the push run and the next merge group shared the Mini and both took 8.3 min instead of 5.9. With merge-queue build concurrency 2 the duplicate would take the second Mini slot from a PR that needs it.

Skipping the duplicate saves 12 to 14 job-minutes and one Mini slot per merge, and 2.4 min of wall for whatever shares the Mini with it.

## What Changes

- `scripts/ci-push-dedupe.sh [--before <sha> --unless-changed <path>...] <owner/repo> <sha> <workflow-file> <job-name>...` (new): asks the GitHub API for runs of the workflow with `event=merge_group` and `head_sha=<sha>`, reads the jobs of each, and prints `skip=true` only when every named job concluded `success` in one of them. Anything else prints `skip=false` with a reason: no merge group run, a named job missing, red, skipped or cancelled, a run that is for another SHA or event, an API error, unreadable JSON. `skip=true` needs positive evidence: one `success` job counted for every named job, from a list that parsed. An API error, an empty or unreadable answer, a missing `jq` or a temp directory that cannot be made also write a `::warning::`. It exits 2 only for wrong arguments; for "could not tell" the answer is `skip=false` and the tests run. A request that hangs ends at the job's 5 minute timeout, which fails `dedupe`, and the tests still run.
- `.github/workflows/ci.yml`: a `dedupe` job (push events only, `ubuntu-latest`, `actions: read`, 5 minute timeout) runs the script for `github.sha` with the two required test job names, `--before github.event.before` and `--unless-changed drive/package-lock.json` (see "The drive runtime cache"), and exposes `skip`. The `test` job gets `needs: dedupe` and `if: ${{ !cancelled() && needs.dedupe.outputs.skip != 'true' }}`, so it is skipped only when `dedupe` ran and said `true`. On a pull request or merge group `dedupe` is skipped and `test` runs as before; if `dedupe` fails, its output is empty and `test` runs.
- The job name `test (<os>)`, the runner routing, the other jobs (`public-safety`, `windows`, `gitleaks`), the triggers and the ruleset are unchanged. `gitleaks`, `public-safety` and `windows` still run on a push: they are cheap and hosted.
- `tests/ci_push_dedupe_test.sh` (new): the decision logic against a fake `gh`. `tests/ci_workflow_test.sh`: the `dedupe` job and the `test` job's `if` are evaluated for every event and every `skip` value, and the required test check names are asserted to be the names `dedupe` looks for.
- Docs: `docs/config.md` (CI card), `docs/operations.md` (What CI runs, merge queue), `docs/scripts.md` and `docs/REFERENCE.md` (the script).

## What a skipped push run reports

A job skipped by `if` concludes `skipped`, which GitHub counts as success for the run, and a matrix job skipped this way is reported once under its unexpanded name (`test (${{ matrix.os }})`), not as `test (ubuntu-latest)` and `test (macos-latest)`. The run's conclusion is therefore `success`: `dedupe` succeeded, the three other jobs ran, the test jobs were skipped. Nothing waits on the two test checks for a push to `main`: the ruleset's required checks gate pull requests and merge groups, where the test jobs always run, and `gate-self-merge` reads a PR's checks. A probe on a scratch branch ran this exact shape on GitHub and recorded the run conclusion and check runs (in the PR's Proof).

## Safety

The skip rests on the API's answer, never on an assumption that a merge group ran. A commit that reached `main` any other way (a direct push, an admin merge, a queue turned off) has no merge group run, so it gets the full run. The check is exact: the same SHA means the same tree, and only a `merge_group` run of this workflow counts, so a pull request run on the same SHA does not.

This change touches no guard hook and no deny rule; an agent cannot do anything after it that it could not before. Already-installed machines need nothing beyond pulling `main`. The Mini is untouched: `dedupe` runs on a hosted runner and the Mini's job hook is unchanged.

## Merge queue concurrency

The owner set the queue to build 3 groups at once and merge up to 3 PRs together (24 Dec 2026). Every queue entry still gets a build of its own on its own head SHA, and what lands on `main` is the head of the last group merged, so the push SHA always has a `merge_group` run on exactly that SHA. The script matches on the exact SHA and never on a PR's own commit or an earlier group's head: a run for any other SHA is ignored (the tests cover a green earlier group next to a red pushed head, and next to a green one). Groups that are rebuilt after an earlier entry fails get new head SHAs and new runs; a stale run for the old SHA cannot match. More concurrent groups make the duplicate costlier (it competes with up to 3 builds for the 2 Mini runners), so the skip saves more, not less.

## The drive runtime cache

The `test` job restores a drive runtime cache keyed on `hashFiles('drive/package-lock.json')`, with no `restore-keys`. A pull request run saves into its own ref scope and a merge group run into its own `gh-readonly-queue` scope; neither can be read by another ref. Only a run on `main` saves a cache every branch can restore. Today the push run is that run, and it would be skipped on every queued merge, so a merge that changes the lockfile would leave `main` without the new key: from then on each pull request's first run and each merge group would rebuild the runtime (`npm ci` and a Chromium download) and save a copy nobody can read, until some push ran the tests. That would spend the minutes this change saves.

So the script takes `--before <sha>` and `--unless-changed <path>`: when the push from `github.event.before` to `github.sha` changes one of the paths (renames included), it prints `skip=false` and the push run tests and saves the cache. The change list comes from the compare API; a failed request, an empty or unparsable answer or 100 or more files (the list may be cut off) is `skip=false` too. The workflow passes `drive/package-lock.json`, and `tests/ci_workflow_test.sh` fails if a file that a `test` cache key is hashed from is not in that list, so a new cache key cannot silently reopen this.

## Non-goals

- No change to which checks are required, to the merge rule (`REVIEWED` and all checks green), or to the ruleset.
- No skip of `public-safety`, `gitleaks` or `windows` on a push.
- No change for pull requests or merge groups: the tests run there every time.
- Test sharding is a separate change (fix-62).

## Overlap

PR #145 (feat-62) touches no workflow file. This change edits `docs/REFERENCE.md`, `docs/config.md` and `docs/scripts.md` as #145 does, in other places: a new row and card for the script, and the CI card.
