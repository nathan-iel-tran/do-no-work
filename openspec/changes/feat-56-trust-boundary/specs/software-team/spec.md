## ADDED Requirements

### Requirement: Threat model on boundary changes
`openspec/config.yaml` SHALL carry a proposal rule that a change altering what a model run can write, or what a team script reads back from a run, includes a `## Threat model` section stating what the agent can write and what the host trusts afterwards. When feat-55's plan checklist (`team_plan_check`) is present, it SHALL add one mechanical finding, `threat model missing for boundary files`, for a current-phase issue whose declared `files` match a boundary path (`bin/team-*`, `bin/team-run-isolated`, `claude/agents/*`, `claude/hooks/*`, the runner image definition) when neither the issue's `context` nor the phase's change files contain a `Threat model` section. That finding SHALL cost no model call and SHALL count as a failed check round like any other checklist finding.

#### Scenario: Boundary issue without a threat model
- **WHEN** a plan's issue declares `bin/team-dispatch` in `files` and no `Threat model` section appears in its context or the phase's change files
- **THEN** the checklist fails with `threat model missing for boundary files` on that issue, and no model check runs (from user; depends on feat-55)

#### Scenario: Non-boundary issue
- **WHEN** an issue declares only `docs/team.md` and `tests/x_test.sh`
- **THEN** no threat-model finding is raised

### Requirement: Seeded trust-boundary lessons
`examples/team/lessons/` SHALL include one lesson file per trust-boundary class (git config and hooks, worktree shared config, refs and replace objects, user settings in model passes, local markdown parsers, here-strings and temp files, credentials in a run), each with `last_verified` and naming the test that enforces it, so a new private config starts with them and the librarian treats them like any other lesson.

#### Scenario: Seeds present
- **WHEN** the owner copies `examples/team/` to a new config directory
- **THEN** `lessons/` holds the seven trust-boundary lessons, each naming an existing `tests/*_test.sh` file (from user)
