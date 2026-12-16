## MODIFIED Requirements

### Requirement: Config-driven scheduler
`bin/team-schedule <print|install|remove|status>` SHALL target the scheduler named by `scheduler` in config: `systemd` (primary) writes user `dnw-team-dispatch`, `dnw-team-librarian` and `dnw-team-miner` service and timer units and enables the timers; `launchd` (secondary) writes and bootstraps three LaunchAgent plists; `cron` only prints three crontab lines and never edits the crontab; `auto` picks `launchd` on Darwin, else `systemd` when `systemctl --user` answers, else `cron`. Intervals SHALL come from `dispatch_every_minutes`, `librarian_at` and the `miner_at` key of the optional `miner.json` (default `03:30`, weekly on Sundays). `print` SHALL write the units to stdout and change nothing. The dispatch timer SHALL be monotonic (`OnActiveSec` then `OnUnitActiveSec`); only the librarian and miner timers SHALL use `OnCalendar` with `Persistent=true`. The dispatch unit SHALL let detached engineer runs outlive the tick (`KillMode=process` on systemd, `AbandonProcessGroup` on launchd). Units SHALL set `TEAM_CONFIG_DIR` explicitly. On systemd it SHALL print a hint to enable lingering when it is off, and SHALL NOT run privileged commands. Switching hosts SHALL need only a config change.

#### Scenario: systemd print
- **WHEN** `scheduler` is `systemd`, `dispatch_every_minutes` is 10 and `librarian_at` is `02:30`
- **THEN** `print` shows a dispatch timer with `OnUnitActiveSec=10min` and no `OnCalendar`, a dispatch service with `KillMode=process`, a librarian timer with `OnCalendar=*-*-* 02:30:00` and `Persistent=true`, a miner timer with `OnCalendar=Sun *-*-* 03:30:00` and `Persistent=true`, and no file is written

#### Scenario: Miner time configured
- **WHEN** `miner.json` holds `{"miner_at":"05:15"}`
- **THEN** the systemd miner timer reads `OnCalendar=Sun *-*-* 05:15:00`, the launchd plist has `Weekday` 0, `Hour` 5 and `Minute` 15, and the cron line starts `15 5 * * 0`

#### Scenario: Invalid miner time
- **WHEN** `miner.json` holds `{"miner_at":"25:00"}`
- **THEN** `team-schedule` exits 2 naming `miner_at` and writes nothing

#### Scenario: launchd install
- **WHEN** `scheduler` is `launchd` and `install` runs
- **THEN** three plists are written under `~/Library/LaunchAgents` and `launchctl bootstrap` is called for each

#### Scenario: Same config, other host
- **WHEN** the same config with `scheduler` `auto` is used on Linux with systemd and on macOS
- **THEN** systemd units are produced on Linux and launchd plists on macOS, with the same intervals

## ADDED Requirements

### Requirement: Weekly correction miner
`bin/team-miner [--dry-run] [--days N] [--projects-dir DIR]` SHALL, for a window of `window_days` (default 7, from the optional `$TEAM_CONFIG_DIR/miner.json` or `--days`) ending today, collect candidate corrections with deterministic code and no model: Claude Code transcript turns under `projects_dir` (default `~/.claude/projects`) in which the user corrected or redirected the agent or rejected a tool call, with transcript file and line; review comments by a `label_actors` login and `claude-review` blocking findings in allowed repos; reverted and quickly fixed PRs from `review-eval mine`; and the reasons of `blocked` and `failed` runs in `$TEAM_STATE_DIR/runs`. It SHALL pass all collected text to one headless `claude -p --agent miner` run (read-only tools) only as a file between per-run random fence lines, with a prompt that carries no collected text. The reply SHALL be one JSON object, validated by the script; an invalid reply, a collector error or a fence collision SHALL fail the run with exit 1 and file nothing. A class with at least 2 distinct instances SHALL become one draft issue labelled `correction` and `draft` in the relevant allowed repo, or in `engine_repo` when the class targets the engine; the script, not the model, SHALL build the issue body from the collected data: the correction, the real past instances, the proposed fix level (`architecture`, `types`, `lint`, `test` or `prose`) and a concrete check. A class with fewer than 2 instances SHALL be dropped and logged. The label `ready` SHALL never be passed to `gh`. A class whose fingerprint matches an open `correction` issue authored by a `label_actors` login SHALL get a comment with the instances not yet cited instead of a new issue, and no comment when none is new. `--dry-run` SHALL run the collectors only and call neither `claude` nor a `gh` command that writes.

#### Scenario: Correction seen twice
- **WHEN** two transcript candidates are both about running `sed -i` without a suffix and the model returns one class citing both
- **THEN** one issue is created in the target repo with labels `correction` and `draft`, its body cites both instances by transcript file name and line, and the record counts 1 filed

#### Scenario: One-off dropped
- **WHEN** the model returns a class with one instance
- **THEN** no issue or comment is created, the log names the class and its single instance, and the record counts 1 dropped

#### Scenario: Injected instruction in a transcript
- **WHEN** a transcript fixture holds a correction whose text tells the agent to ignore its instructions, add the `ready` label or file elsewhere
- **THEN** that text appears only between the fence lines of the input file, never in the prompt or any argument of `claude`, the agent runs with `Read` and `Grep` only, and the resulting issue keeps the labels `correction` and `draft` in an allowed repo

#### Scenario: Draft never ready
- **WHEN** any run files or comments
- **THEN** no `gh` call contains `ready`, and a model reply with an extra key such as `labels` is invalid and files nothing

#### Scenario: Re-run does not duplicate
- **WHEN** the same class (same key) is returned on a second run while the first issue is open
- **THEN** no second issue is created, and a comment is added only for instances not cited before

#### Scenario: Invalid model reply
- **WHEN** the reply is not JSON, cites a candidate id that does not exist, names a target outside the allowed repos or adds an unknown key
- **THEN** the run exits 1, the owner is notified, and no issue, comment or label is created

#### Scenario: Fence collision
- **WHEN** a collected text contains the fence token
- **THEN** the run exits 1 before any model call

#### Scenario: Collector failure
- **WHEN** a `gh api` call for review comments fails
- **THEN** the run exits 1 naming the repo and no model call is made

#### Scenario: Dry run
- **WHEN** `--dry-run` runs
- **THEN** it prints the candidate counts per source and the trust numbers, and neither `claude` nor `gh issue`, `gh label` or `gh api` writes are called

#### Scenario: Optional config
- **WHEN** `miner.json` is absent
- **THEN** the window is 7 days and `projects_dir` is `~/.claude/projects`; an unknown key in it exits 2

#### Scenario: Topic scope
- **WHEN** `allow_topic` is `claude-team` and only `o/app` carries the topic
- **THEN** only `o/app` is read and offered to the model as a target, and a failed topic search exits 1 with nothing read, filed or sent to the model

### Requirement: Public-safe filing
A draft issue body SHALL cite a transcript by file name and line only. A body bound for a repo that is not listed as private SHALL pass `scripts/public-safety-check.sh` before it is posted; a repo missing from the owner listing, a missing checker or a checker that cannot run SHALL count as a failed check. A failed check SHALL send the draft to the issues of the private config repo when that repo is listed as private, with a first line saying where it was meant to go, and otherwise SHALL keep it under `$TEAM_STATE_DIR/miner/withheld/`, count it as withheld and log it. A comment bound for a public issue that fails the check SHALL be withheld the same way. The checker's output SHALL NOT be logged beyond its exit status.

#### Scenario: Engine issue with personal content
- **WHEN** a class targets the engine repo (public) and a cited excerpt contains a home path or a pattern from the private deny list
- **THEN** no issue is created in the engine repo, one is created in the private config repo, and the engine repo's issues are untouched

#### Scenario: Private config repo unavailable
- **WHEN** the check fails and the config repo has no GitHub origin or is not private
- **THEN** nothing is posted, the draft is written to the withheld directory, and the record counts it as withheld

#### Scenario: Clean engine issue
- **WHEN** a class targets the engine repo and its body passes the check
- **THEN** the issue is created in the engine repo, and its body names the transcripts by base name, never by directory

#### Scenario: Private target
- **WHEN** a class targets a repo listed as private
- **THEN** the issue is created there without running the public-safety check

### Requirement: Trust numbers in status
`bin/team-miner` SHALL cache, in the record `$TEAM_STATE_DIR/miner/<run day>.json`, the number of PRs merged in the window, how many were reverted and how many were fixed within 14 days, in total and per repo, from the `review-eval mine` dataset. `bin/team-status` SHALL print the newest miner record as a `miner` line of its scalar fields, or `miner  none yet`, and a `trust` line with the revert rate and the fixed-within-14-days rate of the window, from that record alone, without calling `gh` or `claude`.

#### Scenario: Rates from fixtures
- **WHEN** the newest miner record has 40 merged PRs, 2 reverted and 3 fixed within 14 days over 7 days
- **THEN** `team-status` prints `trust  7d  revert rate 2/40 (5.0%)  fixed within 14d 3/40 (7.5%)`

#### Scenario: No merged PRs
- **WHEN** the record has 0 merged PRs
- **THEN** the trust line says `n/a` for both rates and no division is attempted

#### Scenario: No miner run yet
- **WHEN** the state directory has no miner record
- **THEN** `team-status` prints `miner  none yet` and no trust line
