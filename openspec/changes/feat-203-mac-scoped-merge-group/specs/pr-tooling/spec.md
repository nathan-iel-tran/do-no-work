## ADDED Requirements

### Requirement: Merge group runs the affected macOS suites
For a `merge_group`, `scripts/ci-plan.sh` SHALL plan the macOS shards from the paths changed between the group's base sha and its head commit, so every pull request in the group counts, by the same rules as a pull request: no macOS entry for prose only, `macos-latest` parts 1/2 and 2/2 with suites `full` when a CI file changed or `scripts/ci-touched-suites.sh` prints `full`, otherwise `macos-latest` part 1/1 with the printed suites. The plan SHALL be the full one (parts 1/2 and 2/2, suites `full`) when the base sha is missing or malformed, cannot be fetched, the diff fails or is empty, or `scripts/ci-touched-suites.sh` fails or prints nothing. A `push` SHALL always hold the full macOS plan. The `ubuntu-latest` rows and the names and pass or fail meaning of the required checks `test (ubuntu-latest)` and `test (macos-latest)` SHALL be unchanged, and no job `if:` SHALL be loosened. This replaces, for the pending change `chore-226-ci-plan-macos-scope`, its sentence that a `merge_group` holds the full macOS plan.

#### Scenario: One pull request in the group
- **WHEN** a merge group's diff against its base changes one script that one suite names
- **THEN** the matrix holds `macos-latest` part 1/1 and the suites are that suite and `portability_test.sh`

#### Scenario: Several pull requests in the group
- **WHEN** the diff against the base changes a script in one pull request and a different script in another
- **THEN** the suites are the union for both paths

#### Scenario: Doubt means full
- **WHEN** the base sha is missing, the diff is empty or fails, a path is named by no suite, or a CI script or workflow changed
- **THEN** the matrix holds `macos-latest` parts 1/2 and 2/2 and the suites are `full`

#### Scenario: Push to main
- **WHEN** the event is `push`
- **THEN** the matrix holds `macos-latest` parts 1/2 and 2/2 and the suites are `full`

### Requirement: A scoped merge group pass never skips the push
`ci-push-dedupe.sh` as called by `ci.yml` for a push to `main` SHALL print `skip=true` only when the merge group run of the same sha has `test (ubuntu-latest)`, `test (macos-latest)`, `shard (macos-latest 1/2)` and `shard (macos-latest 2/2)` all at `success`. Only the full macOS plan creates the two `/2` shard jobs, so a scoped or prose-only merge group run leaves the push to run the full macOS set.

#### Scenario: Scoped merge group
- **WHEN** the merge group run of the pushed sha has `test (macos-latest)` green and `shard (macos-latest 1/1)` green but no `shard (macos-latest 1/2)`
- **THEN** the dedupe prints `skip=false` and the push runs the full macOS set

#### Scenario: Full merge group
- **WHEN** the merge group run has both `/2` shards and both required checks green
- **THEN** the dedupe prints `skip=true`

### Requirement: Docs-only skill files do not force the full macOS plan
`scripts/ci-touched-suites.sh` SHALL NOT print `full` because of `claude/skills/tighten/HOOK-INSTALL.md` or a `.md` file under `claude/skills/land/evals/*/graders/`; it SHALL treat them like prose a suite names or no suite names. Other files under those skills, and `tests/suite-seconds.Linux.txt` (read by `run_all_test.sh` and `run_all_parts_test.sh`), keep their existing treatment.

#### Scenario: HOOK-INSTALL.md alone
- **WHEN** the only changed path is `claude/skills/tighten/HOOK-INSTALL.md`
- **THEN** the printed suites are `portability_test.sh`, not `full`
