## ADDED Requirements

### Requirement: Verify skill discovery
`dnw-verify` SHALL work on the git repo that contains the current directory and SHALL find a verify skill only as a directory `.claude/skills/verify-*/` that holds a `SKILL.md`. `dnw-verify --check` SHALL print `verify skill: <path>` for each skill found, or `no verify skill`, run nothing and exit 0 when one exists and 1 when none does. A run with no skill SHALL print `no verify skill` on stderr, exit 3 and write no receipt. With several skills it SHALL run none and exit 2 listing them, unless `--skill <name>` names one (the directory name, or the name without `verify-`). Outside a git repo it SHALL exit 2.

#### Scenario: Skill present
- **WHEN** `.claude/skills/verify-app/SKILL.md` exists and `dnw-verify --check` runs
- **THEN** it prints `verify skill: .claude/skills/verify-app`, exits 0 and no script of the skill has run

#### Scenario: No skill
- **WHEN** the repo has no `.claude/skills/verify-*/SKILL.md`
- **THEN** `--check` prints `no verify skill` and exits 1, and `dnw-verify --feature x` prints `no verify skill` on stderr, exits 3 and creates no `.claude/team/verify/` receipt

#### Scenario: Directory without a SKILL.md
- **WHEN** `.claude/skills/verify-app/` holds scripts but no `SKILL.md`
- **THEN** it is not a verify skill and the result is the same as no skill

#### Scenario: Several skills
- **WHEN** two verify skills exist and `--skill` is not given
- **THEN** nothing runs, both paths are listed and the exit is 2; with `--skill web` only `verify-web` runs

### Requirement: Fixed step order with honest outcomes
For the chosen skill `dnw-verify --feature <text>` SHALL run, from the repo root, `scripts/launch.sh`, then `scripts/doctor.sh` only if launch passed, then `scripts/drive.sh` and every `scripts/drive-*.sh` in name order only if doctor passed, then evidence collection, then `scripts/cleanup.sh`, which SHALL run whenever it exists. Each script SHALL be bounded by `--timeout` seconds (default 600); on expiry it and its descendants SHALL be killed and the step recorded `timeout` with exit 124. A required entry point that does not exist SHALL be recorded `missing` with a null exit, and a step skipped because an earlier one failed SHALL be recorded `not-run` with the reason. Every step SHALL appear in the receipt. The overall exit SHALL be 0 only when every step is `ok` and at least one drive step ran; any `failed`, `timeout`, `missing` or `not-run` step SHALL make it 1. A missing `--feature` SHALL exit 2 before anything runs.

#### Scenario: All steps pass
- **WHEN** the skill's launch, doctor, one drive and cleanup scripts all exit 0
- **THEN** the receipt has those four steps in order, each `ok` with exit 0, `overall_exit` 0, `result` `pass`, and the command exits 0

#### Scenario: Failing doctor
- **WHEN** `doctor.sh` exits 3
- **THEN** the receipt records doctor `failed` with exit 3, every drive step `not-run`, cleanup `ok`, `result` `fail`, and the command exits 1

#### Scenario: Failing drive
- **WHEN** a drive script exits 7
- **THEN** the receipt records that step `failed` with exit 7, cleanup still ran, evidence was still collected and the command exits 1

#### Scenario: Failed launch still cleans up
- **WHEN** `launch.sh` exits 1
- **THEN** doctor and the drive steps are `not-run`, `cleanup.sh` still runs and the command exits 1

#### Scenario: Missing step
- **WHEN** the skill has no `cleanup.sh`, or no drive script
- **THEN** the receipt names that step with status `missing` and a null exit, and the command exits 1; the step is never omitted

#### Scenario: Timeout
- **WHEN** a drive script is still running after `--timeout 1`
- **THEN** its step is `timeout` with exit 124, the process it started is gone, cleanup runs and the command exits 1

#### Scenario: Script not executable
- **WHEN** `launch.sh` exists without the execute bit
- **THEN** the step is `failed` with exit 126 and the log holds the shell's error

#### Scenario: Interrupted
- **WHEN** `dnw-verify` receives `TERM` while a drive script runs
- **THEN** the skill's `cleanup.sh` runs once and the command exits 143 with no receipt

### Requirement: Evidence that survives cleanup
Before `launch`, `dnw-verify` SHALL list the top-level entries of `.verify-evidence/` (ignoring `.state/`). After the drive steps and before `cleanup` it SHALL copy each entry that is new into `.claude/team/verify/<timestamp>/evidence/`, and it SHALL keep each step's output as `.claude/team/verify/<timestamp>/<step>.log`. The receipt's `evidence` list SHALL hold the repo-relative path of every kept file. A copy that fails SHALL be recorded as a failed `evidence` step and fail the run. `.verify-evidence/.state/` SHALL never be copied.

#### Scenario: Cleanup deletes the skill's evidence
- **WHEN** the drive step writes `.verify-evidence/run1/shot.png` and `cleanup.sh` deletes `.verify-evidence/`
- **THEN** `.claude/team/verify/<timestamp>/evidence/run1/shot.png` still exists and the receipt lists it

#### Scenario: State is not evidence
- **WHEN** the skill writes `.verify-evidence/.state/admin.key`
- **THEN** no file of that name is kept and the receipt does not list it

#### Scenario: Earlier runs are not claimed
- **WHEN** `.verify-evidence/old-run/` existed before this run
- **THEN** it is not copied and not listed

### Requirement: Receipt
`dnw-verify` SHALL write `.claude/team/verify/<timestamp>.json` (UTC `YYYYmmddTHHMMSSZ`, with `-2`, `-3` and so on appended when that second is already taken) after cleanup, whatever the outcome, holding `feature`, `commit` (`git rev-parse HEAD`), `dirty` (true when `git status --porcelain` is not empty), `skill` (repo-relative), `started`, `ended`, `steps` (each with `name`, `script`, `status`, `exit`, `seconds`, `log`, and `reason` when `not-run`), `evidence`, `overall_exit` and `result` (`pass` or `fail`). Every path in it SHALL be relative to the repo root. It SHALL print a summary (result, feature, short commit, one line per step with status and exit, the receipt path and the evidence paths) on stdout. It SHALL make git ignore `.claude/team/verify/` by appending it to `info/exclude` when `git check-ignore` does not already ignore it, so a run leaves `git status` clean. A receipt that cannot be written SHALL exit 2.

#### Scenario: Receipt for a passing run
- **WHEN** a run passes on a clean checkout at commit X for feature "export order"
- **THEN** the receipt has `feature` `export order`, `commit` X, `dirty` false, the four steps, a non-empty `evidence` list whose files all exist, and `overall_exit` 0

#### Scenario: Dirty tree
- **WHEN** a tracked file has an uncommitted change
- **THEN** `dirty` is true

#### Scenario: Awkward feature text
- **WHEN** the feature text holds double quotes, a backslash and a newline
- **THEN** the receipt is valid JSON and the feature holds the text with the newline as a space

#### Scenario: Repo stays clean
- **WHEN** a run finishes in a repo that did not ignore `.claude/team/verify/`
- **THEN** `git status --porcelain` is empty and `info/exclude` names that path once, also after a second run
