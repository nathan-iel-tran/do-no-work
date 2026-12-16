## ADDED Requirements

### Requirement: Verify run marker for child steps
`dnw-verify` SHALL export `DNW_VERIFY_RUN` set to the run's timestamp to every step script it runs (`launch`, `doctor`, each drive, `cleanup`), including the steps of `--up` and `--down`, so that a tool a step calls can tell it is inside a receipt run.

#### Scenario: Marker visible to a drive script
- **WHEN** a fake drive script writes `$DNW_VERIFY_RUN` into its evidence
- **THEN** the kept evidence holds the run's timestamp, the same one as the receipt file name

### Requirement: Drive summaries in the receipt
After collecting evidence, `dnw-verify` SHALL find every file named `summary.json` under the run's kept `evidence/` directory whose `schema` field starts with `dnw-drive/`, in path order, and SHALL add to the receipt a `drive` list with one entry per summary: `summary` (repo-relative path), `result`, `visual`, `scenarios`, `passed`, `failed`, `shots`, `visual_failed`, `problems`, `a11y_violations` and `seconds`, read from the summary's `result`, `visual`, `counts` and `seconds`. A summary that is not valid JSON, or whose schema is `dnw-drive/` with a version other than `summary@1`, SHALL be listed with `result` `unreadable`. Any entry whose `result` is not `pass` SHALL fail the run even when every step exited 0. A `summary.json` with any other `schema`, or none, SHALL be ignored. The receipt SHALL hold an empty `drive` list when there is no drive summary. The printed summary SHALL add one line per entry: `drive: <RESULT>  <n> scenarios, <s> shots, <p> problems, <a> a11y  (<summary path>)`, with `, visual <visual value>` after the shot count whenever `visual` is not `compared`.

#### Scenario: Mac receipt says it compared nothing
- **WHEN** a passing drive summary has `visual` `skipped: darwin (baselines are Linux-only)`
- **THEN** the receipt entry carries that `visual` value and the printed line reads `drive: PASS  <n> scenarios, <s> shots, visual skipped: darwin (baselines are Linux-only)`, followed by the problem and a11y counts

#### Scenario: Passing drive
- **WHEN** a drive script writes a `dnw-drive/summary@1` file with `result` `pass`, 9 scenarios and 34 shots under `.verify-evidence/<run>/drive/`
- **THEN** the receipt's `drive` list has one entry with those counts and the repo-relative path of the kept copy, the run passes, and the printed summary has a `drive: PASS  9 scenarios, 34 shots` line

#### Scenario: Swallowed failure
- **WHEN** a drive script runs a drive that wrote `result` `fail` and then exits 0
- **THEN** the receipt's `drive` entry has `result` `fail`, `result` of the receipt is `fail` and the command exits 1

#### Scenario: Unreadable summary
- **WHEN** the kept evidence holds a `summary.json` with schema `dnw-drive/summary@9`
- **THEN** its entry has `result` `unreadable` and the run fails

#### Scenario: Another tool's summary
- **WHEN** the kept evidence holds a `summary.json` with no `schema` field
- **THEN** the `drive` list is empty and the run's result depends only on the steps and evidence

### Requirement: Launch for exploration
`dnw-verify --up [--skill <name>]` SHALL run the skill's `launch.sh` and then `doctor.sh` with the usual per-script timeout, keeping their logs under `.claude/team/verify/up-<timestamp>/`, SHALL take the base URL from the last `READY url=<url>` token in launch's output, write `.claude/team/verify/up.json` holding the skill, the base URL and the start time, print `up: <url>` and exit 0. When launch or doctor fails, times out, or launch printed no `READY url=` token, it SHALL run the skill's `cleanup.sh`, write no `up.json` and exit 1. `--up` while `up.json` exists SHALL exit 2 naming `--down`. `dnw-verify --down` SHALL run `cleanup.sh`, remove `up.json` and exit 0 when cleanup passed, 1 when it failed or nothing was up. A `--feature` run while `up.json` exists SHALL exit 2 with `app is up from --up; run dnw-verify --down first` and run nothing. Neither `--up` nor `--down` SHALL write a receipt.

#### Scenario: Up and down
- **WHEN** the skill's launch prints `READY url=http://127.0.0.1:41237 pid=1` and doctor passes
- **THEN** `dnw-verify --up` prints `up: http://127.0.0.1:41237`, exits 0 and leaves `up.json`; `dnw-verify --down` then runs cleanup, removes `up.json` and exits 0

#### Scenario: No URL from launch
- **WHEN** launch exits 0 but prints no `READY url=` token
- **THEN** cleanup runs, `up.json` is not written and the exit is 1

#### Scenario: Receipt needs a fresh launch
- **WHEN** `up.json` exists and `dnw-verify --feature x` runs
- **THEN** it exits 2 with the `--down` message, no script runs and no receipt is written
