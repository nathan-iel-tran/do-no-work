## Why

fix-65, from the 24 Dec 2026 CI speed review, round 3 (fix 1), approved by the owner on 25 Dec 2026 (T2 workflow change):

- The Mac Mini is the critical path of a pull request, not Ubuntu: its `test (macos-latest)` leg takes 5.9 min alone and 8.1 when the other Mini runner is busy, and 24 of 43 jobs ran with the other runner busy. A pull request is pushed 4.8 times and the full suite re-runs 3.8 times after the first push at 8.4 min each, about 32 min of a PR's 47 CI min.
- The re-pushes are small: of 197 classified re-pushes, 37 changed tests only (median 7 lines) and 15 changed prose only (median 6 lines).
- A full macOS run on a PR push finds little the touched suites would not. Of 56 Mini-era PR runs, 7 were red on macOS only; all seven were real portability failures in a suite whose test file the PR itself changed, or the PR's new suite. None was in an untouched suite.
- The full macOS suite still gates `main`: it runs in the `merge_group` run, so every merged commit passes it. A macOS-only break in an untouched suite would show in the queue about 6 min later and eject the PR.

Expected saving: about 20 min per PR (8.4 to about 4.2 per push) and about three quarters of the Mini load, which also removes most of the contention that makes a shared Mini run 8.1 instead of 5.9.

## What Changes

- `scripts/ci-touched-suites.sh` (new): reads the changed file paths of a pull request on stdin, from the repository root, and prints one line: `full`, or the comma-separated `tests/run-all.sh --only` list of suites to run. It is conservative:
  - An empty list, a path with a character outside letters, digits and `_ . / @ + -`, a path under `tests/` other than a top-level `tests/<name>_test.sh` (helpers, fixtures, the runner), `.github/workflows/ci.yml`, an installer (`install.sh`, `install.ps1`, `scripts/install-manifest.sh`), a Python module in `claude/hooks/`, a file under a skill that has its own unit-test suite in `run-all.sh` (`wanderlog`, `backlog`, `tighten`), a non-prose path with `lib` in it, and a file another file sources, are shared code: `full`. A `git grep` that errors fails the script rather than reading as "no suite names it".
  - `tests/<name>_test.sh` selects itself.
  - A prose path (`docs/`, a top-level `*.md`, `changelog.d/`, `openspec/changes/`) selects the suites that name it, if any.
  - Any other path selects the suites that name its file name or glob its directory, and the same for each script that names it (one script away, and not a script other files source). A path with no such suite is unknown: `full`. It never falls back to no suite.
  - A workflow other than `ci.yml` also selects `ci_workflow_test.sh`, which reads every workflow.
  - A suite that the `test_isolation` shards cover is replaced by its shard, so it runs under the empty `HOME` as in a full run.
  - `portability_test` (the bash 3.2 and BSD scan of every script) is always in the list, so a docs-only change runs it and nothing else, and the list is never empty.
- `.github/workflows/ci.yml`: the `test` job checks out two commits (`fetch-depth: 2`); a step `Pick the suites this pull request touches` runs on `pull_request` for the `macos-latest` entry only, pipes `git diff --no-renames --name-only HEAD^1 HEAD` (the merge commit against the base it was merged onto) into the script and sets its `suites` output; the `Tests` step runs `tests/run-all.sh --only "$SUITES"` when that output is a list, and the full suite otherwise (`push`, `merge_group`, the Ubuntu entry, `full`). No job-level condition changes, so both checks report under `test (ubuntu-latest)` and `test (macos-latest)` for every pull request and merge group.
- `tests/run-all.sh`: `--only` takes a comma-separated list of globs; a run where no suite matches exits 2 instead of passing with nothing run.
- `tests/ci_touched_suites_test.sh` (new): the mapping against throwaway repositories (shared file, unknown file, a suite's own file, a file a suite names, a file a sourced library reaches, docs only, a file name with an odd character, an isolation-covered suite, a deleted suite, the real repository's own suites). `tests/ci_workflow_test.sh`: the event conditions of the new step, the `Tests` step's two shapes, the checkout depth and that no job-level `if` reads a matrix value. `tests/run_all_test.sh`: the comma list and the empty match.
- Docs: `docs/operations.md` (What CI runs, merge queue), `docs/config.md` (CI card), `docs/scripts.md` and `docs/REFERENCE.md` (the script).

## Why it keeps both required checks

`test (macos-latest)` is a job-level matrix entry. A job-level `if` that is false for one entry reports the job once under the unexpanded name `test (${{ matrix.os }})` (run 51568064917), so the required context never arrives and neither branch protection nor the merge queue would ever see it. This change adds no job-level condition: the job always runs and a step inside it chooses the suites. `tests/ci_workflow_test.sh` fails if the job's `if` reads `matrix` or `pull_request`. The Proof of the PR shows both check names on a real pull request run.

## Why "touched" is a lookup, not a path filter

A path filter on `test` would skip the job. A hand-kept table of file to suite would rot. The script reads the tests themselves: a suite is touched when it is the changed file, names a changed file, or globs its directory, and a suite that names a script that names the changed file is touched too (a script that runs a Python helper). When the lookup finds nothing it cannot know, so it runs everything; the cost of a miss is a full run, the cost of a wrong narrow list is a merge queue ejection.

What a narrow list can still miss: a suite that exercises a changed file only through something the script cannot see (a file name built at run time, a data file read through a variable, a script two scripts away, a config file or a sourced library that names it). Following those would pull in most of the suite: for the implementer-agent PR (a87e074) the list is 22 suites with no hop, 26 one script away, 36 following scripts without limit and 48 following libraries too. Round 3 measured 0 of 56 macOS-only reds outside the touched suites, and the merge group runs the full suite on the same tree before it lands on `main`.

Most pull requests of the last two weeks run everything anyway: 25 of the last 40 merged touched `bin/team-lib.sh` (13), `ci.yml` (7), the test runner (2), an installer (1), a Python hook module (1) or a skill with its own unit tests (1). The estimate of 20 min per PR assumed a narrow list on every push; on that mix the macOS suite time falls by about a quarter (mean 0.755 of the full suite's recorded seconds), and by about two thirds on the 15 that narrow. The Proof of the PR gives the numbers.

## Safety

- The Ubuntu leg runs the full suite on every event. The merge group and the push run the full suite on both legs. Only the macOS leg of a `pull_request` narrows.
- The script's output reaches the shell as an environment variable (`SUITES`), never as `${{ }}` text inside the script, and only suite names the script checked exist in `tests/` are printed, so a file name in a PR cannot inject a command.
- A `git diff` or script failure, or a checkout that is not a merge commit, fails the step and so the check. It never falls back silently.
- No guard hook, deny rule or settings file changes; an agent can do nothing after this that it could not before. The Mini and its job hook are untouched. An installed machine needs nothing beyond `dnw-apply` (this change installs nothing).

## Non-goals

- No change to the required checks, their names, the ruleset or the merge rule.
- No narrowing on `merge_group`, `push` or on Ubuntu, and no skip of `public-safety`, `windows` or `gitleaks`.
- No test sharding (fix-62, PR #148, on hold) and no change to the Mini's runner count.
- No run of touched suites on the Mini before the push (round 3 fix 2), no merge-group skip when the tree equals the PR head (fix 3).
- No ranking or timing data for suites; a suite is selected or not.

## Overlap

PR #147 (fix-61) just merged and added `dedupe` and the `if` on `test`; this change builds on it and leaves both alone. PR #148 (fix-62) is on hold and edits the same `Tests` step; whichever lands second rebases.
