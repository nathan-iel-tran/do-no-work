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
`bin/team-miner [--dry-run] [--days N] [--projects-dir DIR]` SHALL, for a window of `window_days` (default 7, from the optional `$TEAM_CONFIG_DIR/miner.json` or `--days`) ending today, collect candidate corrections with deterministic code and no model: Claude Code transcript turns under `projects_dir` (default `~/.claude/projects`) in which the user corrected or redirected the agent or rejected a tool call, with transcript file and line; review comments by a `label_actors` login and `claude-review` blocking findings in allowed repos; reverted and quickly fixed PRs from `review-eval mine`; and the reasons of `blocked` and `failed` runs in `$TEAM_STATE_DIR/runs`. It SHALL pass all collected text to one headless `claude -p --agent miner` run that has no tools and no MCP servers, only on stdin between per-run random fence lines, with a prompt and arguments that carry no collected text. The reply SHALL be one JSON object, validated by the script, whose classes each carry a `rule` named `<tool or language>: <pattern> -> <consequence>` (one line of at most 120 characters) and a `fix_level`; a class whose rule does not have that shape SHALL be dropped and logged, and the valid classes of the reply are still used. An invalid reply, a collector error or a fence collision SHALL fail the run with exit 1 and file nothing. A class SHALL be counted by its distinct source events ever seen across runs, kept in the ledger as the tally of its fingerprint. An event SHALL be one transcript session (its `sessionId`, else its file), with a message replayed into another transcript file counted once by its timestamp and text; one PR review for inline review comments; one PR for conversation comments and `claude-review` findings; one PR for a mined defect; one run. Several candidates from one event count once, and an event is never a comment URL or a file alone. With 1 event the class SHALL only be logged; with 2 or more it SHALL become one draft issue labelled `correction` and `draft` in the relevant allowed repo, or in `engine_repo` when the class targets the engine (promotion at 3 is the next requirement); the script, not the model, SHALL build the issue body from the collected data: the correction, the real past instances, the proposed fix level (`architecture`, `types`, `lint`, `test` or `prose`) and a concrete check. A class with only 1 distinct event SHALL be logged and counted as dropped, its event kept in the tally. The label `ready` SHALL be passed to `gh` only by the promotion below, and a label SHALL be created only when it is missing, never overwritten. Every text of the model or a candidate that reaches an issue SHALL be neutralised so it cannot mention a user, reference or close an issue, or render a link, image or tag. A class SHALL be identified by a fingerprint of its key and target. The ledger of filed drafts in the state directory SHALL be consulted first, because `gh search` is eventually consistent, then the open `correction` issues authored by a `label_actors` login. A ledger issue SHALL be checked for state: an open one SHALL get a comment with the instances not yet cited instead of a new issue, and no comment when none is new; a closed one SHALL count as recurred, and a class with at least 2 distinct source events among the instances not yet cited SHALL get a new draft that says `Recurred after <url>` and cites only those, otherwise it SHALL be dropped and logged; the new draft SHALL start its tally from those new events. A failed state lookup SHALL fail the run, except that an issue `gh` reports as not found SHALL count as closed and be logged. Label names SHALL be matched case-insensitively and the existing names used. The ledger entry of an issue SHALL be written right after it is created, so a failure after the first of several filings is recovered by a re-run without search. The model input SHALL list the tally, one line per ledger class with its key, target, event count, state and rule (never its correction or quotes), so a class logged with one event is found again under the same key. A run that writes SHALL hold a lock in the state directory, taken the way the team lock is; a second run while it is held SHALL exit 3 with a message naming the lock and do nothing, and a lock whose process is dead and older than `max_run_minutes` SHALL be taken over by one run only, serialised by a `lock.takeover` marker (a run that finds the marker held exits 3 asking to retry; one older than 2 minutes is cleared). `--dry-run` SHALL run the collectors only, take no lock and call neither `claude` nor a `gh` command that writes.

#### Scenario: Correction seen twice
- **WHEN** two transcript candidates are both about running `sed -i` without a suffix and the model returns one class citing both
- **THEN** one issue is created in the target repo with labels `correction` and `draft`, its body cites both instances by transcript file name and line, and the record counts 1 filed

#### Scenario: One-off dropped
- **WHEN** the model returns a class with one instance
- **THEN** no issue or comment is created, the log names the class, the tally keeps its event with state `logged`, and the record counts 1 dropped

#### Scenario: Class not named as a rule
- **WHEN** the model returns one class whose `rule` is empty or has no `<tool or language>: ` prefix or no ` -> ` consequence, and one well-formed class
- **THEN** the unnamed class is logged as dropped and not tallied, the other is filed, and the run exits 0

#### Scenario: Tally across runs
- **WHEN** the same class (same key and target) is returned in three weekly runs, each citing a different session, and its fix level is `lint`
- **THEN** week one logs it only, week two creates the draft, and week three comments with the new instance and promotes it

#### Scenario: One review is one event
- **WHEN** a class cites three inline comments of one PR review, and then one comment of another review
- **THEN** the three comments are one event and the class is only logged; adding the other review makes two events and files the draft; two conversation comments on one PR are one event and comments on two PRs are two

#### Scenario: Replayed session
- **WHEN** a resumed session replays a message (same timestamp and text) into a second transcript file, or two files carry one `sessionId`
- **THEN** the replayed message is one candidate and the files of one `sessionId` are one event

#### Scenario: Logged class found again
- **WHEN** a class was logged with one event in an earlier run
- **THEN** the next model input lists its key, target, event count, state and rule but not its correction text, and a second event under that key files the draft

#### Scenario: Concurrent run
- **WHEN** a run holds the lock and a second `team-miner` starts
- **THEN** the second exits 3 with `another run holds the lock`, calls neither `gh` nor `claude`, and the first run's lock is released when it ends, also after a failure

#### Scenario: Same event again
- **WHEN** a later run returns the class citing only events the tally already holds
- **THEN** the tally does not grow and nothing is promoted or filed because of it

#### Scenario: Injected instruction in a transcript
- **WHEN** a transcript fixture holds a correction whose text tells the agent to ignore its instructions, add the `ready` label or file elsewhere
- **THEN** that text appears only between the fence lines of the stdin input, never in the prompt or any argument of `claude`, the agent runs with `--tools ""` and no MCP servers, and the resulting issue keeps the labels `correction` and `draft` in an allowed repo

#### Scenario: No ready below three events
- **WHEN** a run files or comments on a class with fewer than 3 distinct events
- **THEN** no `gh` call contains `ready`, and a model reply with an extra key such as `labels` is invalid and files nothing

#### Scenario: Re-run does not duplicate
- **WHEN** the same class is returned on a second run right after the first issue was filed, and `gh search` returns nothing yet
- **THEN** no second issue is created, and a comment is added only for instances not cited before

#### Scenario: Closed issue recurs
- **WHEN** the ledger issue of a class is closed and the class returns with two new distinct sources
- **THEN** a new draft is created that says `Recurred after` the closed issue's URL and cites only the new instances, the ledger points at it, and no comment goes on the closed issue; with one new source or none the class is dropped and logged

#### Scenario: Deleted ledger issue
- **WHEN** `gh issue view` on a ledger issue says it could not be resolved
- **THEN** the run does not fail, the log says the issue is gone, and the class follows the closed-issue path; any other `gh` error still fails the run

#### Scenario: Visibility check errors
- **WHEN** the check of whether a comment's instances are private fails or prints nothing
- **THEN** the comment for a public issue is withheld, as it is for a private instance

#### Scenario: Existing label in another case
- **WHEN** the repo has the labels `Correction` and `Draft`
- **THEN** none is created and the issue carries `Correction` and `Draft`

#### Scenario: Same key, other target
- **WHEN** the same key is returned for another repo
- **THEN** it is a distinct class and gets its own issue

#### Scenario: One event counts once
- **WHEN** a class cites two lines of one transcript, or two findings of one `claude-review` comment
- **THEN** it has one distinct event and is logged only

#### Scenario: Neutralised text
- **WHEN** a candidate or the model's rule holds `@someone fixes #12`, a markdown link or an HTML tag
- **THEN** the issue holds none of them as live markup: no mention, no reference or closing keyword target, no link, image or tag, and the hidden class marker is intact

#### Scenario: Existing labels kept
- **WHEN** the repo already has the label `correction`
- **THEN** it is not created again and no label is created with `--force`

#### Scenario: Failure between two filings
- **WHEN** the second of two issues fails to create
- **THEN** the run exits 1 with the first issue in the ledger, and a re-run, with `gh search` empty, files only the second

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

### Requirement: Promotion of repeated classes
A class with 3 or more distinct source events SHALL be promoted to `ready` by the miner when its `fix_level` is `lint` or `test` and is listed in `auto_ready_levels` of the optional `miner.json` (default `["lint","test"]`; only those two values are valid, and `[]` turns promotion off). The miner SHALL first add the acceptance line `add the check plus a test that fails on a real past instance (quoted below)` to the issue body, then in one `gh issue edit` remove `draft` and add `ready`, with the `gh` identity it runs under, which is the owner's on purpose. At most `max_auto_ready` (integer, default 3) classes SHALL be promoted per run, the one with most events first; the rest stay drafts until a later run. A class SHALL NOT be promoted, and SHALL stay a draft listed as `needs-owner`, when its level is not in `auto_ready_levels`, when any of its instances was private and its issue is in a public repo, when its draft was filed in another repo than its target (a rerouted draft), or when the repo has no `ready` label (none is created); a closed issue SHALL NOT be promoted. The level used SHALL be the one the issue was filed with: the ledger pins `fix_level`, `check` and `rule` when the draft is created, a different level in a later reply SHALL NOT change them (the log says so), and a promotion SHALL NOT proceed when the issue body does not state the pinned level. The cap SHALL be rolling: no promotion while `max_auto_ready` promotions are already recorded for the last 7 days in the append-only `promotions` dates of the ledger (a recurrence resets the class but never those dates), and a run with no candidates SHALL still promote what waits. A promoted issue that is open and carries none of `ready`, `claimed:eng`, `needs-human` and `question` SHALL be marked `owner_held` in the ledger (state `owner-held`) and `ready` SHALL NOT be added again; the owner putting `ready` back clears it, and a closed issue SHALL be marked closed and not looked at again. A failed promotion SHALL fail the run and leave a draft; a re-run SHALL finish it without a second issue or a second acceptance line. The ledger SHALL give each class the state `logged` (1 event, no issue), `draft`, `ready`, `needs-owner` or `owner-held`.

#### Scenario: Third event promotes
- **WHEN** a `lint` class reaches 3 distinct events across runs and its draft is open in a private target repo that has a `ready` label
- **THEN** the issue body gains the acceptance line, `draft` is removed and `ready` added in one edit made after the body edit, the record counts 1 promoted and the ledger state is `ready`

#### Scenario: Architecture stays a draft
- **WHEN** a class whose `fix_level` is `architecture` reaches 3 events
- **THEN** its issue keeps `correction` and `draft`, no `gh` call contains `ready`, and the ledger state is `needs-owner`

#### Scenario: Rolling cap
- **WHEN** two promotable classes exist and `max_auto_ready` is 1
- **THEN** one is promoted, a second run the same day and one 6 days later promote nothing, and a run 8 days later, even with no candidates, promotes the other

#### Scenario: Cap across a recurrence
- **WHEN** `max_auto_ready` is 1, a class is promoted, its issue is closed, and the same day it recurs with 3 new events next to another class at 3 events
- **THEN** the new draft and the other class both stay drafts, because the earlier promotion still counts

#### Scenario: Injected key
- **WHEN** a model reply, steered by injected text, files three instances of one session under the key of a class at two events and gives it another level and check
- **THEN** the class gains one event, keeps its pinned level and check, and on a class at one event the same reply reaches two events and a draft, never `ready`

#### Scenario: Pinned level
- **WHEN** a `lint` draft gets a third event and the model now says `architecture`, or an `architecture` draft gets a third event and the model now says `lint`
- **THEN** the ledger keeps the level and check of the filed issue, the log names the disagreement, and only the first is promoted

#### Scenario: Owner removes ready
- **WHEN** a promoted, open issue has lost `ready` and carries no dispatcher label
- **THEN** the ledger marks it `owner_held`, no run adds `ready` again, `team-status` shows `held by owner`, and a `claimed:eng` label is not a hold

#### Scenario: Promotion switched off
- **WHEN** `miner.json` holds `{"auto_ready_levels":[]}`
- **THEN** no class is promoted, a class at 3 events is `needs-owner`, and `{"auto_ready_levels":["architecture"]}` exits 2

#### Scenario: Private source in a public repo
- **WHEN** a class filed in a public repo gains a third event from a transcript
- **THEN** the comment is withheld, no `ready` is applied and the ledger state is `needs-owner`

#### Scenario: Rerouted draft
- **WHEN** the draft of a class was sent to the private config repo instead of its target
- **THEN** it is never promoted and shows as `needs-owner`

#### Scenario: Failed promotion
- **WHEN** `gh issue edit` fails during a promotion
- **THEN** the run exits 1, the issue still carries `draft` and not `ready`, and a re-run promotes it without creating a second issue

### Requirement: Public-safe filing
A draft issue body SHALL cite a transcript by file name and line only. Each candidate SHALL carry its source visibility: a transcript, a repo listed as private, a repo missing from the listing and a run without a repo count as private. A class with any private instance SHALL be filed only in a repo listed as private, else sent to the private config repo or withheld as below, whatever the public-safety check says. A body bound for a repo that is not listed as private, with only public instances, SHALL pass `scripts/public-safety-check.sh` before it is posted; a repo missing from the owner listing, a missing checker or a checker that cannot run SHALL count as a failed check. A failed check SHALL send the draft to the issues of the private config repo when that repo is listed as private, with a first line saying where it was meant to go, and otherwise SHALL keep it under `$TEAM_STATE_DIR/miner/withheld/`, count it as withheld and log it. A comment bound for a public issue that fails the check SHALL be withheld the same way. The checker's output SHALL NOT be logged beyond its exit status.

#### Scenario: Private source in a public target
- **WHEN** a class targets a public repo and one instance is a transcript line or a review comment of a private repo, even a clean one
- **THEN** no issue is created in the public repo; it goes to the private config repo, or is withheld when that repo is unavailable

#### Scenario: Engine issue with personal content
- **WHEN** a class targets the engine repo (public), all its instances are public, and a cited excerpt contains a home path or a pattern from the private deny list
- **THEN** no issue is created in the engine repo, one is created in the private config repo, and the engine repo's issues are untouched

#### Scenario: Private config repo unavailable
- **WHEN** the check fails or an instance is private, and the config repo has no GitHub origin or is not private
- **THEN** nothing is posted, the draft is written to the withheld directory, and the record counts it as withheld

#### Scenario: Clean engine issue
- **WHEN** a class targets the engine repo, all its instances are public and its body passes the check
- **THEN** the issue is created in the engine repo, and its body names the transcripts by base name, never by directory

#### Scenario: Private target
- **WHEN** a class targets a repo listed as private
- **THEN** the issue is created there without running the public-safety check

### Requirement: Trust numbers in status
`bin/team-miner` SHALL cache, in the record `$TEAM_STATE_DIR/miner/<run day>.json`, the number of PRs merged in the window, how many were reverted and how many were fixed within 14 days, in total and per repo, from the `review-eval mine` dataset. `bin/team-status` SHALL print the newest miner record as a `miner` line of its scalar fields, or `miner  none yet`, and a `trust` line with the revert rate and the fixed-within-14-days rate of the window, without calling `gh` or `claude`. Each run that finishes SHALL keep its date and rates in `last-good.json`; when the newest record has no rates, the `trust` line SHALL show those with `as of <date>`, and a failed newest run SHALL be flagged on it. After them `bin/team-status` SHALL print the tally from `ledger.json`: a `tally` line counting the classes by state, then one row per class (state, distinct events, rule) with `needs-owner` first, then `held by owner`, `draft`, `ready` and `logged`, at most 20 rows and a count of the rest. An unreadable ledger SHALL exit 1 naming it.

#### Scenario: Tally rows
- **WHEN** the ledger holds six classes in the states `needs-owner` (two), `owner-held`, `draft`, `ready` and `logged`
- **THEN** `team-status` prints `tally  6 classes: 2 needs-owner, 1 held by owner, 1 draft, 1 ready, 1 logged` and the six rows in that state order, larger counts first within a state

#### Scenario: Rates from fixtures
- **WHEN** the newest miner record has 40 merged PRs, 2 reverted and 3 fixed within 14 days over 7 days
- **THEN** `team-status` prints `trust  7d  revert rate 2/40 (5.0%)  fixed within 14d 3/40 (7.5%)`

#### Scenario: No merged PRs
- **WHEN** the record has 0 merged PRs
- **THEN** the trust line says `n/a` for both rates and no division is attempted

#### Scenario: Failed run
- **WHEN** the newest record is a failed run with no rates and `last-good.json` holds the rates of 2026-12-18
- **THEN** `team-status` prints the `trust` line with those rates, `as of 2026-12-18` and `run <date> failed`

#### Scenario: No miner run yet
- **WHEN** the state directory has no miner record
- **THEN** `team-status` prints `miner  none yet` and no trust line
