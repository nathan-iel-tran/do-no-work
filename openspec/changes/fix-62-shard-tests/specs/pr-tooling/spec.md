## ADDED Requirements

### Requirement: Test parts
`tests/run-all.sh --part <i>/<n>` SHALL run only the suites of part i of n (1 <= i <= n). The split SHALL deal the suites out longest first, each to the part with the least recorded seconds so far and, on a tie, the lowest part number, with ties between equal seconds broken by suite name, using the seconds in `tests/suite-seconds.$(uname -s).txt` when that file exists, else `tests/suite-seconds.txt`, unless `SUITE_SECONDS` names another file (one `<suite> <seconds>` per line, `#` lines ignored) and 5 seconds for a suite with no entry. The same inputs SHALL give the same split on every call. Within a run, `tests/run-all.sh` SHALL launch the suites of the selected part longest recorded seconds first, ties by suite name, then the skill suites. `--list --part <i>/<n>` SHALL print that part's suite names. `--part` SHALL combine with `--only` (both must match); a part that holds none of the `--only` suites SHALL print `part <i>/<n> holds no suite that matches --only <glob>` and exit 0, while an `--only` that matches no suite of `--list` SHALL still exit 2. `--check-parts <n>` SHALL print one line per part and exit 0 only when every suite of `--list` is in exactly one of the n parts, no part is empty and no part holds a name that is not in `--list`; otherwise it SHALL name the problem and exit 1. A malformed `--part` or `--check-parts` value SHALL exit 2. A suite SHALL never be left out of every part: a new `tests/*_test.sh` with no entry in the seconds file lands in a part.

#### Scenario: Parts cover the suite list
- **WHEN** the suites of parts 1 to n of n are listed, for n from 1 to 5
- **THEN** together they are exactly the `--list` set and no suite appears twice

#### Scenario: Balanced on the recorded seconds
- **WHEN** the recorded seconds of the two parts of 2 are summed
- **THEN** the larger is at most 1.2 times the smaller

#### Scenario: New suite
- **WHEN** a suite has no entry in the seconds file
- **THEN** it counts as 5 seconds and is in exactly one part

#### Scenario: Seconds file per OS
- **WHEN** `tests/suite-seconds.<uname -s>.txt` exists and `SUITE_SECONDS` is unset
- **THEN** it is the seconds file; without it `tests/suite-seconds.txt` is used, and an explicit `SUITE_SECONDS` always wins

#### Scenario: Launch order
- **WHEN** a part runs
- **THEN** its suites start in order of recorded seconds, highest first, ties by name

#### Scenario: Bad value
- **WHEN** `--part 3/2`, `--part 0/2`, `--part 1`, or `--check-parts 0` is given
- **THEN** run-all exits 2

#### Scenario: A part with none of the --only suites
- **WHEN** `--only b*` names a suite of part 2 and `--part 1/2` is given
- **THEN** run-all runs nothing, says part 1/2 holds no suite that matches, and exits 0; with an `--only` that matches no suite at all it exits 2

#### Scenario: A covered suite whose shards are in another part
- **WHEN** the isolation shards are in part 1 and a hook suite they cover is in part 2
- **THEN** `--part 2/2` reports that suite `covered` and does not run it, `--part 1/2` runs it inside its shards, and across the two parts it runs once; `--only` still decides whether a shard is selected, `--part` does not

#### Scenario: A part drops or repeats a suite
- **WHEN** the split assigns a suite to no part, to two parts, or a name that is not in `--list`, or leaves a part empty
- **THEN** `--check-parts` exits 1 and prints `missing from every part:`, `in more than one part:`, `not a suite:` or `part <i>/<n> is empty` with the name

### Requirement: CI runs the tests in parts
In `.github/workflows/ci.yml` a matrix job `shard` SHALL run one job per operating system and part, named `shard (<os> <i>/<n>)`, each running `tests/run-all.sh --check-parts <n>` and then `tests/run-all.sh --part <i>/<n>`. The rows of each operating system SHALL be exactly parts 1 to n of the same n. A job `test` named `test (<os>)` for `ubuntu-latest` and `macos-latest` SHALL run on a GitHub-hosted runner, need `dedupe` and `shard`, and fail unless the result of `shard` is `success`, so the required checks stay `test (ubuntu-latest)` and `test (macos-latest)`. On the self-hosted runner `JOBS` SHALL be sized so that the parts that run at once together use the machine's cores once. The runner routing of the shard jobs SHALL be the routing the `test` job had. The `test (<os>)` job SHALL run in a cancelled run too (`always()`), where it fails, so that a cancelled run never leaves a skipped required check. The `shard` job SHALL take the `needs: dedupe` and job condition the `test` job had (`fix-61-skip-push-retest`), and `test (<os>)` SHALL be skipped exactly when `dedupe` says `skip=true`, so a push to `main` whose merge group passed still skips the tests. On a pull request the macOS shards SHALL pass the touched-suite list of `fix-65-macos-touched-suites` as `--only <list> --part <i>/<n>`.

This requirement replaces, for the pending changes `fix-61-skip-push-retest` (the `dedupe` job gates `shard`; the cache key it checks is the `shard` job's), `fix-65-macos-touched-suites` (the step that reads `github.event_name` is a step of `shard`), `fix-54-macos-ci-on-mini` ("macOS test leg runner"), `fix-60-merge-group-mini` ("Merge group macOS leg runs on the Mini") and `fix-47-macos-suite-time` ("Isolated suites run once"), what they say about the `test` job: the routing of the `macos-latest` entry, the job-local temp step, the cache key, the rule that the steps do not read `github.event_name`, and the one line that names the self-hosted label are those of the `shard` job (`JOBS` on the Mini is 5 per shard, not 6), while the `test` job is the hosted aggregator; and a suite the isolation shards cover is `covered` whenever every shard is selected by `--only`, whichever part holds it.

#### Scenario: Required checks unchanged
- **WHEN** the jobs of `ci.yml` are listed
- **THEN** the checks named `test (ubuntu-latest)` and `test (macos-latest)` exist and no other job has either name

#### Scenario: A shard fails
- **WHEN** any shard job fails or is cancelled
- **THEN** both `test (<os>)` checks fail once every shard job has finished

#### Scenario: A cancelled run
- **WHEN** a run is cancelled while the shard jobs are still running
- **THEN** both `test (<os>)` checks run, report the shard result `cancelled`, and fail instead of being skipped

#### Scenario: A push whose merge group passed
- **WHEN** `dedupe` outputs `skip=true` on a push to `main`
- **THEN** the `shard` jobs and both `test (<os>)` jobs are skipped

#### Scenario: A shard row is missing
- **WHEN** the matrix has parts 1 and 2 of 2 for one operating system but only part 1 for another
- **THEN** `tests/ci_workflow_test.sh` fails

#### Scenario: Part count disagrees
- **WHEN** a row names part 1 of 2 and another row of the same operating system names part 2 of 3
- **THEN** `tests/ci_workflow_test.sh` fails
