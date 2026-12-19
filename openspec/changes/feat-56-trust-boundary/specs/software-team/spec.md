## ADDED Requirements

### Requirement: Threat model rule for boundary changes
`openspec/config.yaml` SHALL carry a proposal rule. A change that alters what a model run can write, or what a team script reads back from a run, SHALL include a `## Threat model` section that states what the agent can write and what the host trusts afterwards. `docs/team.md` SHALL keep the current threat model table and the list of declared crossings into a run. A plan-check finding in feat-55's checklist is out of scope for this change.

#### Scenario: Rule present
- **WHEN** a proposal is written for a change that edits `bin/team-dispatch`
- **THEN** `openspec/config.yaml`'s proposal rules ask for a `## Threat model` section with both columns (from user)

### Requirement: Seeded trust-boundary lessons
`examples/team/lessons/` SHALL include one lesson file per trust-boundary class, each with `last_verified` and naming the test that enforces it. The classes are: git config and hooks; worktree shared config; refs and replace objects; user settings in model passes; local markdown parsers; here-strings and temp files; credentials in a run; files read by name from a run directory; and CI paths in a pushed branch.

#### Scenario: Seeds present
- **WHEN** the owner copies `examples/team/` to a new config directory
- **THEN** `lessons/` holds the nine trust-boundary lessons, and each names an existing `tests/*_test.sh` file (from user)
