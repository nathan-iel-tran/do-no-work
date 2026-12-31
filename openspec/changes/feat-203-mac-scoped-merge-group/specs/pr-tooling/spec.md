## ADDED Requirements

### Requirement: Merge group runs the affected macOS suites
For a `merge_group`, `scripts/ci-plan.sh` SHALL plan the macOS shards from the paths changed between the group's base sha and its head commit, so every pull request in the group counts, by the same rules as a pull request: no macOS entry for prose only, `macos-latest` parts 1/2 and 2/2 with suites `full` when a CI file changed or `scripts/ci-touched-suites.sh` prints `full`, otherwise `macos-latest` part 1/1 with the printed suites. The plan SHALL be the full one (parts 1/2 and 2/2, suites `full`) when the base sha is missing or malformed, cannot be fetched, the diff fails or is empty, or `scripts/ci-touched-suites.sh` fails or prints nothing. A `push` SHALL always hold the full macOS plan. The Ubuntu leg SHALL keep running the full suite, split into three parts when the macOS rows are the full two parts and four otherwise (the rule of `chore-263-ubuntu-three-parts-when-macos-full`). The names and pass or fail meaning of the required checks `test (ubuntu-latest)` and `test (macos-latest)` SHALL be unchanged, and no job `if:` SHALL be loosened. For the pending changes this replaces: `chore-226-ci-plan-macos-scope` ("`merge_group` and `push` ... full" and "A failure of `scripts/ci-touched-suites.sh` ... SHALL fail the `plan` job": a `merge_group` now falls back to the full plan instead), `fix-65-macos-touched-suites` (the `merge_group` macOS entry runs the full suite) and `chore-263-ubuntu-three-parts-when-macos-full` (a `merge_group` gets three Ubuntu parts only when its macOS rows are full).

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
`ci-push-dedupe.sh` as called by `ci.yml` for a push to `main` SHALL be given the four job names below, replacing for the pending change `fix-61-skip-push-retest` its requirement that the call names only `test (ubuntu-latest)` and `test (macos-latest)`, and SHALL print `skip=true` only when the merge group run of the same sha has `test (ubuntu-latest)`, `test (macos-latest)`, `shard (macos-latest 1/2)` and `shard (macos-latest 2/2)` all at `success`. Only the full macOS plan creates the two `/2` shard jobs, so a scoped or prose-only merge group run leaves the push to run the full macOS set.

#### Scenario: Scoped merge group
- **WHEN** the merge group run of the pushed sha has `test (macos-latest)` green and `shard (macos-latest 1/1)` green but no `shard (macos-latest 1/2)`
- **THEN** the dedupe prints `skip=false` and the push runs the full macOS set

#### Scenario: Full merge group
- **WHEN** the merge group run has both `/2` shards and both required checks green
- **THEN** the dedupe prints `skip=true`

### Requirement: A newer push to main replaces an older unfinished run
`.github/workflows/ci.yml` SHALL keep the workflow-level concurrency group `ci-${{ github.ref }}` with `cancel-in-progress: true` and SHALL set no job-level `concurrency`, so a push to `main` cancels an older push run of the same ref that has not finished (all its jobs, as before), the newest push run always runs to the end, and the shards of one run never cancel each other. A pull request or merge group run SHALL NOT be cancelled by a push run, because their refs differ. `ci-push-dedupe.sh` SHALL count only `merge_group` runs on the pushed sha with every named job at `success`, so a cancelled run of any event never counts as a pass and never makes the newest push skip.

#### Scenario: Burst of merges
- **WHEN** a second push to `main` arrives while the first push run is still running
- **THEN** the first run is cancelled and the second runs the full macOS set to the end unless a third replaces it

#### Scenario: Cancelled run on the pushed sha
- **WHEN** the only runs on the pushed sha are a cancelled merge group run and a green push run
- **THEN** the dedupe prints `skip=false`

### Requirement: Docs-only skill files do not force the full macOS plan
`scripts/ci-touched-suites.sh` SHALL NOT print `full` because of `claude/skills/tighten/HOOK-INSTALL.md` or a `.md` file under `claude/skills/land/evals/*/graders/`; it SHALL treat them like prose a suite names or no suite names. This replaces, for the pending change `fix-65-macos-touched-suites`, its rule that anything under `claude/skills/tighten` prints `full`, for those two files only. Other files under those skills, and `tests/suite-seconds.Linux.txt` (read by `run_all_test.sh` and `run_all_parts_test.sh`), keep their existing treatment.

#### Scenario: HOOK-INSTALL.md alone
- **WHEN** the only changed path is `claude/skills/tighten/HOOK-INSTALL.md`
- **THEN** the printed suites are `portability_test.sh`, not `full`
