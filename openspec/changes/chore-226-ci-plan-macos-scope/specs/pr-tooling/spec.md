## ADDED Requirements

### Requirement: CI plans the macOS shards per event
A hosted `plan` job of `.github/workflows/ci.yml` SHALL run `scripts/ci-plan.sh` and output the shard matrix and the suites, and the `shard` job SHALL need `plan`, take its matrix from that output and run only when `plan` succeeded. The matrix SHALL always hold the four `ubuntu-latest` parts. For a pull request, read from the changed paths of the merge commit against its first parent: when every path is prose (`docs/*`, `changelog.d/*`, `openspec/changes/*`, a top-level `*.md`, `LICENSE`) it SHALL hold no macOS entry; when a path is under `.github/`, is `scripts/ci-*.sh`, or is under `tests/` and is not a top-level `tests/<name>_test.sh`, or when `scripts/ci-touched-suites.sh` prints `full`, it SHALL hold `macos-latest` parts 1 and 2 of 2 and the suites SHALL be `full`; otherwise it SHALL hold `macos-latest` part 1 of 1 and the suites SHALL be the list `scripts/ci-touched-suites.sh` printed. For `merge_group` and `push` it SHALL hold `macos-latest` parts 1 and 2 of 2 and the suites SHALL be `full`. A failure of `scripts/ci-touched-suites.sh`, or a checkout that is not a merge commit on a pull request, SHALL fail the `plan` job rather than fall back to a wider or narrower plan. This replaces the step-based sentences and scenarios of the unarchived `fix-65-macos-touched-suites` change: suite picking moves from a `shard` step to the `plan` job, and no `shard` step reads `github.event_name`.

#### Scenario: Prose-only pull request
- **WHEN** a pull request changes only files under `docs/` and `changelog.d/`
- **THEN** the matrix holds no `macos-latest` entry and `test (macos-latest)` still reports success

#### Scenario: CI file changed
- **WHEN** a pull request changes `tests/run-all.sh`
- **THEN** the matrix holds `macos-latest` parts 1/2 and 2/2 and the suites are `full`

#### Scenario: Scoped pull request
- **WHEN** a pull request changes one script and `scripts/ci-touched-suites.sh` prints `a_test.sh,portability_test.sh`
- **THEN** the matrix holds one `macos-latest` part `1/1` and the suites are `a_test.sh,portability_test.sh`

#### Scenario: Merge group
- **WHEN** the event is `merge_group` or `push`
- **THEN** the matrix holds `macos-latest` parts 1/2 and 2/2 and the suites are `full`

#### Scenario: Scoping fails
- **WHEN** `scripts/ci-touched-suites.sh` exits non-zero on a pull request
- **THEN** `scripts/ci-plan.sh` exits non-zero, the `plan` job fails and both required checks fail
