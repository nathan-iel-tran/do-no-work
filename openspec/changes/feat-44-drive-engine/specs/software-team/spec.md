## MODIFIED Requirements

### Requirement: Engineer verify grant
The default engineer allowlist in `bin/team-dispatch` SHALL contain `Bash(dnw-verify:*)` and `Bash(dnw-drive:*)`, SHALL contain no other `dnw-` entry, and SHALL contain no entry that names a path under `.claude/skills` or a script of a verify skill. The generated settings file's deny list SHALL be unchanged. `eng_allowed_tools`, when set, SHALL still replace the default list whole. The grant is not containment and the docs SHALL say so: the engineer can author or edit verify scripts, scenarios and baselines and run them through `dnw-verify` and `dnw-drive`, the same trust the allowlist gives `make`, `npm` and `./tests/*`; neither `dnw-verify` nor `dnw-drive` is a sandbox, and `dnw-drive` only refuses non-local URLs.

#### Scenario: Default list
- **WHEN** `eng_allowed_tools` is empty and a run starts
- **THEN** the `--allowedTools` argument holds `Bash(dnw-verify:*)` and `Bash(dnw-drive:*)`, exactly two `dnw-` entries, and no entry containing `.claude/skills`, `verify-`, `launch.sh`, `drive.sh` or `drive-`

#### Scenario: The limit is stated
- **WHEN** `docs/team.md` describes the verify and drive grants
- **THEN** it says the engineer can author verify scripts, scenarios and baselines and run them through `dnw-verify` and `dnw-drive`, that this is the same trust as `make`, `npm` and `./tests`, that neither tool is a sandbox, and that a PR changing a baseline always goes to a human

#### Scenario: Custom list wins
- **WHEN** `eng_allowed_tools` is `["Read"]`
- **THEN** the argument is `Read` and holds no `dnw-verify` or `dnw-drive` entry

### Requirement: Run outcome and the Lessons check
When an engineer process has exited, the next tick SHALL finalise its record from `.claude/team/result.json` in the worktree: `pr` with a PR URL whose body has a line starting `## Lessons`, and that passes the baselines check, becomes `pr`; `pr` without it becomes `failed` with reason `missing lessons`; `handoff` with `.claude/HANDOFF.md` present becomes `handoff`, and without it `failed`; `question` becomes `question` as the engineer questions requirement says, and `failed` when `.claude/HANDOFF.md` is missing or the question is not a non-empty string of at most 4000 bytes; `blocked` becomes `blocked` with the given reason; a missing or invalid result file or a non-zero exit becomes `failed`. The baselines check SHALL list the PR's changed files with `gh pr diff <url> --name-only`; when any path matches `*/drive-baselines/*` (case-insensitive, `*` crossing `/`), the body SHALL hold a line `## Baselines changed` and SHALL name every such path, otherwise the record becomes `failed` with reason `missing baselines section` naming the first unlisted path; a failed file listing SHALL make it `failed` with reason `cannot read PR files: <error>`. A live run older than `max_run_minutes` SHALL be killed and recorded `failed` with reason `timeout`. For `failed` and `blocked` the dispatcher SHALL remove `claimed:eng`, add `needs-human` and comment the status and reason on the issue, and SHALL never re-add `ready`. The Lessons and baselines checks SHALL run only on finalisation, never per turn.

#### Scenario: PR with Lessons
- **WHEN** the result is `{"status":"pr","pr":"<url>"}`, the PR body has `## Lessons` and the PR changes no baseline
- **THEN** the record status is `pr` and the issue keeps `claimed:eng`

#### Scenario: PR without Lessons
- **WHEN** the result names a PR whose body has no `## Lessons` heading
- **THEN** the record status is `failed` with reason `missing lessons`, `needs-human` is added and a comment is posted

#### Scenario: Baseline change listed
- **WHEN** the PR changes `.claude/skills/verify-app/drive-baselines/home/mobile-open.png` and its body has `## Lessons` and a `## Baselines changed` section naming that path
- **THEN** the record status is `pr`

#### Scenario: Baseline change not listed
- **WHEN** the PR changes a file under `drive-baselines/` and its body has no `## Baselines changed` section, or the section omits that path
- **THEN** the record is `failed` with reason `missing baselines section` naming the path, `needs-human` is added and a comment is posted

#### Scenario: File list unavailable
- **WHEN** `gh pr diff --name-only` fails
- **THEN** the record is `failed` with reason `cannot read PR files: <error>`

#### Scenario: Denied tool
- **WHEN** the engineer writes `{"status":"blocked","reason":"denied: Bash(docker:*)"}`
- **THEN** the record is `blocked` with that reason and the issue gets `needs-human` and a comment

#### Scenario: Question without a handoff file
- **WHEN** the result is `{"status":"question","question":"which format?"}` and `.claude/HANDOFF.md` is absent
- **THEN** the record is `failed` with reason `question without HANDOFF.md`, `needs-human` is added, nothing is posted as a question and no `question` label is added

#### Scenario: Unusable question text
- **WHEN** the result has `status` `question` and `question` is missing, not a string, only whitespace, or longer than 4000 bytes
- **THEN** the record is `failed` with an `invalid question` or `question too long` reason and no `team question` comment is posted

#### Scenario: Crash with no result
- **WHEN** `claude` exits non-zero and no result file exists
- **THEN** the record is `failed` with the exit code in the reason

#### Scenario: Runaway run
- **WHEN** a run has been live longer than `max_run_minutes`
- **THEN** its process is killed and the record is `failed` with reason `timeout`

## ADDED Requirements

### Requirement: Engineer drive step
`claude/agents/eng.md` SHALL tell the engineer, when `dnw-verify --check` finds a verify skill that has a `scenarios/` directory, to do the following before the receipt run: start the app with `dnw-verify --up`; explore the changed feature with `dnw-drive` against the printed URL (open, snapshot, act by reference, shot, problems); add or extend a scenario under the skill's `scenarios/` that proves the change, using `dnw-drive save` as a starting point when useful; make `dnw-drive list` and `dnw-drive run --only <id>` pass; then `dnw-drive close` and `dnw-verify --down`, and commit. It SHALL forbid weakening a scenario, an `allow` entry or a visual tolerance to get a pass. It SHALL say that an intended visual change is recorded on Linux with `dnw-drive run --update-baselines --only <id>` in a commit of its own, that after the receipt the engineer runs `dnw-drive baseline-diff` and puts its `## Baselines changed` block in the PR body, and that such a PR always ends `needs-human`, which is expected. It SHALL say that a failing receipt is fixed in the code or reported `blocked`, never by re-running. When the skill has no `scenarios/` directory the engineer SHALL run the receipt as before and say under `## Proof` that the skill has no scenarios. The agent file body SHALL stay under 120 lines.

#### Scenario: Agent file checked
- **WHEN** the agents test reads `claude/agents/eng.md`
- **THEN** it finds `dnw-verify --up`, `dnw-verify --down`, `dnw-drive snapshot`, `dnw-drive save`, `dnw-drive list`, `dnw-drive run --only`, `--update-baselines`, `dnw-drive baseline-diff`, `## Baselines changed`, `needs-human` and `scenarios/` in it, and the body is under 120 lines

#### Scenario: Order of the finish steps
- **WHEN** the agents test reads the finish section
- **THEN** the `dnw-verify --up` instruction comes before the `dnw-verify --feature` instruction, `dnw-verify --down` comes between them, and `dnw-drive baseline-diff` comes after the `dnw-verify --feature` instruction and before the PR body is written
