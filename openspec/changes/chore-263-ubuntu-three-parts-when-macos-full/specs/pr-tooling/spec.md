## ADDED Requirements

### Requirement: Ubuntu part count follows the macOS rows
The `ubuntu-latest` rows of the `shard` matrix SHALL be parts 1 to 3 of 3 when the macOS rows are `macos-latest` parts 1 and 2 of 2 (a `merge_group`, a `push`, or a pull request whose plan is `full`), and parts 1 to 4 of 4 otherwise (a pull request with no macOS entry or with `macos-latest` part 1 of 1). The `static` job SHALL run `--check-parts` for 3, 4 and the macOS part count.

#### Scenario: Full macOS rows
- **WHEN** the event is `merge_group` or `push`, or a pull request changes `tests/run-all.sh`
- **THEN** `ubuntu-latest` has parts 1 to 3 of 3 and `macos-latest` has parts 1 to 2 of 2

#### Scenario: Scoped or prose pull request
- **WHEN** a pull request changes only prose, or one script with scoped suites
- **THEN** `ubuntu-latest` has parts 1 to 4 of 4

#### Scenario: Static job misses a part count
- **WHEN** the `static` job runs `--check-parts 4` but not `--check-parts 3`
- **THEN** `tests/ci_workflow_test.sh` fails

These requirements replace, for the pending changes `chore-226-ci-plan-macos-scope` ("The matrix SHALL always hold the four `ubuntu-latest` parts") and `chore-218-ubuntu-four-parts-static-once` ("Hosted Linux leg runs in four parts": Ubuntu parts 1 to 4 of 4 and the per-count `--check-parts` run in `static`), what they say about the Ubuntu rows: they are three or four parts by the rule above, not always four.
