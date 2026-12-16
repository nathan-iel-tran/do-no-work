## MODIFIED Requirements

### Requirement: Engineer verify grant
The default engineer allowlist in `bin/team-dispatch` SHALL contain `Bash(dnw-verify:*)` and `Bash(dnw-drive:*)`, SHALL contain no other `dnw-` entry, and SHALL contain no entry that names a path under `.claude/skills` or a script of a verify skill. The generated settings file's deny list SHALL be unchanged. `eng_allowed_tools`, when set, SHALL still replace the default list whole. The grant is not containment and the docs SHALL say so: the engineer can author or edit verify scripts and scenarios and run them through `dnw-verify` and `dnw-drive`, the same trust the allowlist gives `make`, `npm` and `./tests/*`; neither `dnw-verify` nor `dnw-drive` is a sandbox, and `dnw-drive` only refuses non-local URLs.

#### Scenario: Default list
- **WHEN** `eng_allowed_tools` is empty and a run starts
- **THEN** the `--allowedTools` argument holds `Bash(dnw-verify:*)` and `Bash(dnw-drive:*)`, exactly two `dnw-` entries, and no entry containing `.claude/skills`, `verify-`, `launch.sh`, `drive.sh` or `drive-`

#### Scenario: The limit is stated
- **WHEN** `docs/team.md` describes the verify and drive grants
- **THEN** it says the engineer can author verify scripts and scenarios and run them through `dnw-verify` and `dnw-drive`, that this is the same trust as `make`, `npm` and `./tests`, and that neither tool is a sandbox

#### Scenario: Custom list wins
- **WHEN** `eng_allowed_tools` is `["Read"]`
- **THEN** the argument is `Read` and holds no `dnw-verify` or `dnw-drive` entry

## ADDED Requirements

### Requirement: Engineer drive step
`claude/agents/eng.md` SHALL tell the engineer, when `dnw-verify --check` finds a verify skill that has a `scenarios/` directory, to do the following before the receipt run: start the app with `dnw-verify --up`; explore the changed feature with `dnw-drive` against the printed URL (open, snapshot, act by reference, shot, problems); add or extend a scenario under the skill's `scenarios/` that proves the change, using `dnw-drive save` as a starting point when useful; make `dnw-drive list` and `dnw-drive run --only <id>` pass; then `dnw-drive close` and `dnw-verify --down`, and commit. It SHALL forbid weakening a scenario, an `allow` entry or a visual tolerance to get a pass, SHALL say that an intended visual change is recorded with `dnw-drive run --update-baselines --only <id>` in a commit of its own, listed under `## Proof` with the diff images, and SHALL say that a failing receipt is fixed in the code or reported `blocked`, never by re-running. When the skill has no `scenarios/` directory the engineer SHALL run the receipt as before and say under `## Proof` that the skill has no scenarios. The agent file body SHALL stay under 120 lines.

#### Scenario: Agent file checked
- **WHEN** the agents test reads `claude/agents/eng.md`
- **THEN** it finds `dnw-verify --up`, `dnw-verify --down`, `dnw-drive snapshot`, `dnw-drive save`, `dnw-drive list`, `dnw-drive run --only`, `--update-baselines` and `scenarios/` in it, and the body is under 120 lines

#### Scenario: Order of the finish steps
- **WHEN** the agents test reads the finish section
- **THEN** the `dnw-verify --up` instruction comes before the `dnw-verify --feature` instruction, and `dnw-verify --down` comes between them
