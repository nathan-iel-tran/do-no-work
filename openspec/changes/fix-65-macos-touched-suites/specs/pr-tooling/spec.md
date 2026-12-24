## ADDED Requirements

### Requirement: The macOS leg of a pull request runs the suites the change touches
On a `pull_request` event the `macos-latest` entry of the `test` job in `.github/workflows/ci.yml` SHALL run `tests/run-all.sh --only <suites>`, where `<suites>` is the output of `scripts/ci-touched-suites.sh` for the pull request's changed files, and SHALL run the full `tests/run-all.sh` when that output is `full`. On `merge_group`, `push` and every other event the macOS entry SHALL run the full suite, and the `ubuntu-latest` entry SHALL run the full suite on every event. The changed files SHALL be those of `git diff --no-renames --name-only HEAD^1 HEAD` in a checkout of depth 2, the pull request's merge commit against the base it was merged onto. A checkout that is not a merge commit (no `HEAD^2`), a failure of that diff and a failure of the script SHALL fail the step. The suite list SHALL reach the `Tests` step as an environment variable and never as expression text inside the script.

The narrowing SHALL NOT be a job-level condition. The `test` job's `if` SHALL NOT read `matrix` or `pull_request`, so the job runs for every entry on every event and its checks stay `test (ubuntu-latest)` and `test (macos-latest)`; a matrix job skipped at job level reports under the unexpanded name `test (${{ matrix.os }})` and the required contexts never arrive. The only step of the `test` job that SHALL read `github.event_name` is the one that picks the suites; this narrows the sentence of the `fix-60-merge-group-mini` change that none do, which meant that a merge group on the Mini gets the same steps as a push, and it still does.

#### Scenario: Pull request, macOS entry
- **WHEN** the event is `pull_request` and the matrix entry is `macos-latest`
- **THEN** the step that picks the suites runs and the `Tests` step runs only the listed suites

#### Scenario: Pull request, Ubuntu entry
- **WHEN** the event is `pull_request` and the matrix entry is `ubuntu-latest`
- **THEN** the step that picks the suites is skipped and the full suite runs

#### Scenario: Merge group and push
- **WHEN** the event is `merge_group` or `push` and the matrix entry is `macos-latest`
- **THEN** the step that picks the suites is skipped and the full suite runs

#### Scenario: Both required checks report
- **WHEN** a pull request or a merge group runs `ci.yml`
- **THEN** the checks `test (ubuntu-latest)` and `test (macos-latest)` both report, each under its own name

#### Scenario: The list is full
- **WHEN** `scripts/ci-touched-suites.sh` prints `full`
- **THEN** the macOS entry runs `tests/run-all.sh` with no `--only`

### Requirement: Touched suites are chosen conservatively
`scripts/ci-touched-suites.sh` SHALL read changed file paths, one per line, on stdin, from the root of a git checkout, and SHALL print one line on stdout: `full`, or a comma-separated list of suite file names for `tests/run-all.sh --only`. It SHALL write to stderr a `scope:` line for each path it classifies (the suites it selects, or that no suite names a prose path) and a last line with the answer; when a path makes the answer `full` the last line says why and the paths after it (it reads them sorted) get no line. It SHALL print `full` when the input is empty, when any path has a character outside letters, digits and `_ . / @ + -` (and SHALL NOT echo such a path), and when any path is shared code: a path under `tests/` that is not a top-level `tests/<name>_test.sh`, `.github/workflows/ci.yml`, `install.sh`, `install.ps1`, `scripts/install-manifest.sh`, a Python module in `claude/hooks/` (the hooks load them by module name), anything under the skill directories whose unit tests `tests/run-all.sh` lists (`claude/skills/wanderlog`, `backlog`, `tighten`), a path that is not prose and contains `lib`, and a file that another file sources.

For any other path it SHALL select: for `tests/<name>_test.sh`, that suite when it exists; for a prose path (under `docs/`, `changelog.d/` or `openspec/changes/`, a top-level `*.md`, or `LICENSE`), the suites that name the path; for a code path, the suites that name its file name or contain `<dir>/*` for its directory, and the same suites for each script that names it. A script here is a tracked file that is not under `tests/`, `docs/`, `changelog.d/`, `openspec/` or `.github/`, not `*.md` and not `package-lock.json`, that ends in `.sh`, `.py` or `.mjs` or starts with `#!`, and that no other file sources; the lookup goes one script away, no further, and a named script that other files source is not followed. For a path under `.github/workflows/` other than `ci.yml` it SHALL also select `ci_workflow_test.sh`, the suite that reads every workflow. It SHALL print `full` for a code path that selects no suite. It SHALL replace a selected suite that `tests/isolation-suites.sh` lists as covered by the shard that runs it. It SHALL always include `portability_test.sh`. It SHALL list only files that exist in `tests/`, sorted and without repeats, and SHALL NOT print an empty list. It SHALL exit 0 once it has printed an answer and non-zero only for wrong usage, when it cannot read the checkout, and when a `git grep` it ran failed (an error, not "no match"); it SHALL print no answer then.

#### Scenario: Shared code
- **WHEN** a changed path is `bin/team-lib.sh`, a file under `tests/` that is not a suite, `.github/workflows/ci.yml`, `install.sh` or `install.ps1`
- **THEN** the output is `full`

#### Scenario: A suite's own file
- **WHEN** the only changed path is `tests/foo_test.sh`
- **THEN** the output is `foo_test.sh,portability_test.sh`

#### Scenario: A file a suite names
- **WHEN** the only changed path is `bin/foo` and `tests/foo_test.sh` names `bin/foo`
- **THEN** the output includes `foo_test.sh` and no suite that names neither `bin/foo` nor a file that names it

#### Scenario: A file reached through a script
- **WHEN** the changed path is `bin/helper.py`, `bin/gate.sh` names `helper.py`, and `tests/gate_test.sh` names `gate.sh`
- **THEN** the output includes `gate_test.sh`

#### Scenario: Unknown file
- **WHEN** a changed code path is named by no suite and by no script that a suite names
- **THEN** the output is `full`

#### Scenario: Further away than one script, or only through data
- **WHEN** a changed code path is named only by a script that no suite names (even if a suite names a script that names that one), by a script that other files source, or by a data file such as a `.json`
- **THEN** the output is `full`

#### Scenario: Another workflow
- **WHEN** the changed path is `.github/workflows/other.yml`
- **THEN** the output includes `ci_workflow_test.sh`

#### Scenario: Docs only
- **WHEN** every changed path is under `docs/` or `changelog.d/` and no suite names them
- **THEN** the output is `portability_test.sh`

#### Scenario: Odd file name
- **WHEN** a changed path contains a space, a quote, a `$` or a backtick
- **THEN** the output is `full`

#### Scenario: Modules and skills with their own unit tests
- **WHEN** a changed path is `claude/hooks/guard_log.py` or a file under `claude/skills/wanderlog/`
- **THEN** the output is `full`, even when a suite names the file

#### Scenario: A grep that fails
- **WHEN** `git grep` exits with an error while the script looks for the suites that name a file
- **THEN** the script exits non-zero and prints no answer, so the step fails and the suites are not narrowed on a lookup that did not run

#### Scenario: Covered suite
- **WHEN** a selected suite is one that `tests/isolation-suites.sh` lists
- **THEN** the output names the isolation shard that runs it instead of the suite

#### Scenario: Deleted suite
- **WHEN** the only change is a deleted `tests/gone_test.sh`
- **THEN** the output is `portability_test.sh`, not a name that does not exist

### Requirement: run-all takes several globs and never runs nothing
`tests/run-all.sh --only <globs>` SHALL accept one glob or several separated by commas and run a suite when its name matches any of them. When no suite matches, it SHALL print `no suite matches --only <globs>` and exit 2, so a filter that names nothing never passes.

#### Scenario: Several globs
- **WHEN** the user runs `tests/run-all.sh --only 'a_test.sh,b_test.sh'`
- **THEN** only those two suites run and the table lists both

#### Scenario: Nothing matches
- **WHEN** the user runs `tests/run-all.sh --only 'nothing*'`
- **THEN** it prints `no suite matches --only nothing*` and exits 2
