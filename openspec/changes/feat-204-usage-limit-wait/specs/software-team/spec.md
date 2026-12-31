## ADDED Requirements

### Requirement: Wait out a usage limit
When an engineer process has exited without a result file and the last JSON object of its run's log segment is the CLI's own result (`type` `result`) with `is_error` true, `api_error` `usage_limit_reached` and `api_error_status` 429, the next tick SHALL record the run `waiting` instead of `failed`, whatever the exit code. Nothing else SHALL trigger it: not text the engineer wrote, not issue or comment text, not an earlier line of the log, and not a result file. A `waiting` run SHALL keep `claimed:eng`, SHALL get no `needs-human` label and no comment, and SHALL leave its worktree untouched. The record SHALL carry `resume_after` (UTC, ISO 8601) and `limit_waits`, the number of waits so far for this issue; a run started from `ready` SHALL reset `limit_waits` to 0.

The reset time SHALL come only from the `result` field of that object, in the form `resets <h>[:<mm>]am|pm (<Zone>)` with `<Zone>` a name known to the host's zone database, read as the first such local clock time after the modification time of the run's exit file. It SHALL be unusable when the text does not have that form, the zone is unknown, the hour or minute is out of range, or the time falls more than 6 hours after the exit (a clock time already past rolls to the next day and so counts as too far). With a usable reset time, `resume_after` SHALL be that time plus 60 seconds. Otherwise `resume_after` SHALL be 60 minutes after the exit. When the exit file's modification time cannot be read, the run SHALL be handled as before (`failed`, no wait).

A tick SHALL resume a `waiting` record in its kept worktree, in the `keep` resume mode, once `resume_after` is not in the future, under the same checks as any resume (the issue open with `claimed:eng` and no `needs-human`, the repo allowed, the issue text unchanged since approval), and never earlier. A host that was off past the reset time SHALL resume on its first tick. A `waiting` record whose `resume_after` is missing or unreadable (never written by this requirement) SHALL count as due. The resume SHALL give the engineer what the limited run had: the `keep` prompt, plus a pointer to `HANDOFF.md` and the answer file when the run had one. The dispatcher SHALL keep the answer text in a file of its own in the state directory, never in the run directory the engineer can write, and SHALL write the answer file from it under the new fence. Relabelling a `waiting` issue `ready` SHALL keep its worktree, as for a `failed` run. The tick lock and the `running` record written when a run starts SHALL ensure two ticks never start the same run. In a dry run the tick SHALL print what it would resume.

At most 6 waits SHALL be allowed per issue run. When the run that ended on the limit would be the 7th wait, the run SHALL be recorded `failed` with a reason naming the limit and handed to `needs-human` as any failed run is. A wait SHALL NOT be counted as a failed attempt.

This requirement SHALL replace the "non-zero exit becomes `failed`" clause of the Run outcome requirement for the usage limit case only, and SHALL replace the ordering sentence of the Zero-token status requirement with: running, `question`, `answered`, `waiting`, handoff, blocked and failed. `bin/team-status` SHALL list a `waiting` run after any `running`, `question` and `answered` run and before `handoff`, with `waiting until <resume_after>` and `wait <limit_waits> of 6` in place of the reason.

#### Scenario: Usage limit with a reset time
- **WHEN** the engineer exits 1 with no result file and the CLI result says the limit resets at a clock time 7 minutes after the exit, in a zone the host knows
- **THEN** the record is `waiting` with `resume_after` 60 seconds after that clock time, `limit_waits` 1, the issue keeps `claimed:eng` with no `needs-human` and no comment, and the worktree is unchanged

#### Scenario: Zone and day boundary
- **WHEN** the reset text names `12:30am` in `Australia/Sydney` and the run exited at 13:23 UTC on 30 December
- **THEN** `resume_after` is 13:31:00 UTC on 30 December; and with `UTC`, `America/New_York` and `12pm` the time is read in that zone and `12pm` is noon

#### Scenario: Reset time not usable
- **WHEN** the reset text is missing, has another form, names an unknown zone, is already past at the exit, or is more than 6 hours away
- **THEN** `resume_after` is 60 minutes after the exit and the run is still `waiting`

#### Scenario: Forged limit text
- **WHEN** the engineer's own output, the issue text or a comment contains a usage limit message, or the final result object is a success whose `result` text quotes one, or an earlier object in the log is a usage limit and the last one is not
- **THEN** the run is handled as before: `failed` with the exit code, and no wait

#### Scenario: Not before the reset
- **WHEN** a tick runs while `resume_after` is in the future
- **THEN** no engineer starts for that record and nothing about the issue changes

#### Scenario: Resume after the reset, including a host that slept
- **WHEN** a tick runs after `resume_after`, even hours after it
- **THEN** the engineer starts in the kept worktree with the keep-mode prompt, its commits and files are still there, and the record is `running`

#### Scenario: Two ticks at once
- **WHEN** two ticks run at the same moment over a record that is due
- **THEN** exactly one engineer starts, and the other tick starts nothing (it exits 3 when it met the lock)

#### Scenario: Limit during an answered resume
- **WHEN** a run resumed with an answer ends on the usage limit and the wait is over
- **THEN** the resume prompt points at `HANDOFF.md` and at an answer file carrying the same answer under the new fence, and the question count is unchanged

#### Scenario: Relabelled while waiting
- **WHEN** a person puts `ready` on a `waiting` issue
- **THEN** the next run starts in the kept worktree with its files

#### Scenario: Wait bound
- **WHEN** a run that already waited 6 times ends on a usage limit
- **THEN** the record is `failed`, the issue gets `needs-human` and a comment, and no further wait is recorded

#### Scenario: Status
- **WHEN** the state holds a `waiting` record
- **THEN** `team-status` lists it with the resume time and `wait <n> of 6`, and `--json` carries `resume_after` and `limit_waits`
