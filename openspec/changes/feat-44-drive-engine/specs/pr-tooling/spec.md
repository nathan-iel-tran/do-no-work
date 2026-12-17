## ADDED Requirements

### Requirement: Drive baselines are on the human floor
The built-in review policy's `human_floor` list (feat-40's "Review human floor") SHALL also hold `**/drive-baselines/**`, so that a PR in any repo using the reusable review workflow that adds, modifies, deletes or renames a file under a `drive-baselines/` directory at any depth gets `needs-human` with the reason `human_floor` naming that path, is never handed to the second check, and never receives `REVIEWED` from any AI pass. A repository's policy SHALL have no way to remove the glob. This requirement SHALL be implemented only after feat-40's policy code is on `main`, in a PR of its own.

#### Scenario: Baseline image changed
- **WHEN** a PR changes only `.claude/skills/verify-app/drive-baselines/home/mobile-open.png`, and the first pass covered every other file with no findings
- **THEN** the outcome is `needs-human` with the reason `human_floor` naming that path, and no second check runs

#### Scenario: Baseline deleted or moved
- **WHEN** a PR deletes a file under `drive-baselines/`, or renames one out of it
- **THEN** the outcome is `needs-human` with the reason `human_floor`

#### Scenario: Case variant
- **WHEN** a PR adds `.claude/skills/verify-app/Drive-Baselines/x.png`
- **THEN** the outcome is `needs-human` with the reason `human_floor`

#### Scenario: Scenario file alone
- **WHEN** a PR changes only `.claude/skills/verify-app/scenarios/home.yaml`
- **THEN** the baseline floor does not apply, and the PR is reviewed under the repo's other rules
