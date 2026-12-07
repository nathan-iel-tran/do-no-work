## ADDED Requirements

### Requirement: Research ends in a validated OpenSpec change
`claude/skills/research/SKILL.md` SHALL direct the agent to finish with an `openspec/changes/<id>/` in the target repo holding `proposal.md`, `design.md`, `research.md`, `tasks.md` and spec deltas, and to run `openspec validate <id> --strict` until it is clean. The skill SHALL NOT direct the agent to write implementation code, and SHALL NOT be tied to a particular source or target stack.

#### Scenario: New feature with no source
- **WHEN** the user asks to research a new feature with nothing to port
- **THEN** the skill skips mining and real-run capture and marks each scenario as coming from the user or from research

#### Scenario: Port request
- **WHEN** the user asks to research porting a system into an OpenSpec repo
- **THEN** the skill's last step writes the change, validates it strictly, and stops before implementation

### Requirement: Mined behaviour is never invented
The skill SHALL direct mining agents to record each behaviour as a `### Requirement:` with at least one `#### Scenario:` (WHEN/THEN) or as a `### Invariant:`, each with the source location that enforces it, and to record anything the source does not clearly express as an `uncertainty` entry rather than a Requirement.

#### Scenario: Unclear source behaviour
- **WHEN** a mining agent cannot tell from the source what happens on a path
- **THEN** the path is listed under uncertainties in `research.md`, not written as a Requirement

### Requirement: Scenarios trace to evidence
The skill SHALL direct the agent to link each parity scenario to a captured real run (fixture) or mark it `unverified`, and to keep sourced facts, inference and recommendation separate in `research.md` with links and dates for external claims.

#### Scenario: Scenario without a recorded run
- **WHEN** no captured run exercises a scenario's path
- **THEN** the scenario is marked `unverified` and `tasks.md` gets a task to construct an input that exercises it
