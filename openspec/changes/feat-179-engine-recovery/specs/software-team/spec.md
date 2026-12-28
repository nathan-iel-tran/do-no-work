## MODIFIED Requirements

### Requirement: Run outcome and the Lessons check
When an engineer process has exited, the next tick SHALL finalise its record from `.claude/team/result.json` in the worktree: `pr` with a PR URL whose body has a line starting `## Lessons` becomes `pr`; `pr` without it becomes `failed` with reason `missing lessons`; `handoff` with `.claude/HANDOFF.md` present becomes `handoff`, and without it `failed`; `question` becomes `question` as the engineer questions requirement says, and `failed` when `.claude/HANDOFF.md` is missing or the question is not a non-empty string of at most 4000 bytes; `blocked` becomes `blocked` with the given reason; a missing or invalid result file or a non-zero exit becomes `failed`. A live run older than `max_run_minutes` SHALL be killed and recorded `failed` with reason `timeout`. For `failed` and `blocked` the dispatcher SHALL remove `claimed:eng`, add `needs-human` and comment the status and reason on the issue, and SHALL NOT re-add `ready` except through the requeue after an engine change requirement. The Lessons check SHALL run only on finalisation, never per turn.

#### Scenario: PR with Lessons
- **WHEN** the result is `{"status":"pr","pr":"<url>"}` and the PR body has `## Lessons`
- **THEN** the record status is `pr` and the issue keeps `claimed:eng`

#### Scenario: PR without Lessons
- **WHEN** the result names a PR whose body has no `## Lessons` heading
- **THEN** the record status is `failed` with reason `missing lessons`, `needs-human` is added and a comment is posted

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

### Requirement: Requeue after an engine change
Each run record SHALL store the `engine_sha` the attempt started under (the commit `dnw-apply` last recorded as applied) and an `attempts` array with one entry per run number holding `run`, `status`, `reason`, `engine_sha`, `started`, `ended`, `cost_usd`, `turns` and `duration_ms`. Each tick, after reaping and before claiming, the dispatcher SHALL relabel an issue `ready` and remove `needs-human` when its record is `failed`, the record's `engine_sha` and the current one are both known and differ, no requeue was made for the current sha, fewer than two requeues were made for the issue, the issue is open and carries `needs-human`, its repo is allowed, and no comment by a `label_actors` login other than the dispatcher's own failure comment follows the failure, and the issue's title and body still equal the text kept when the claim was approved. It SHALL record the requeue before relabelling. A `blocked` record SHALL never be requeued.

#### Scenario: Engine changed since the failure
- **WHEN** a run failed under sha A, `needs-human` is on the issue and the applied sha is now B
- **THEN** the next tick removes `needs-human`, adds `ready` and records the requeue for B

#### Scenario: Same sha
- **WHEN** the applied sha equals the sha the failed run started under
- **THEN** the issue is not relabelled

#### Scenario: Two requeues ever
- **WHEN** an issue has been requeued twice and fails again under a third sha
- **THEN** it is not relabelled

#### Scenario: Blocked is never requeued
- **WHEN** the record is `blocked`, whatever the sha
- **THEN** the issue is not relabelled

#### Scenario: A person spoke after the failure
- **WHEN** a `label_actors` login commented on the issue after the failure comment
- **THEN** the issue is not relabelled

#### Scenario: The text changed after the failure
- **WHEN** the issue's title or body differs from the approved text kept for the run, or that copy is missing
- **THEN** the issue keeps `needs-human`, is not relabelled and the skip is logged with the reason

### Requirement: Lessons in the engineer prompt
Before a run starts the dispatcher SHALL write `lessons.md` in the run directory: the lessons of the issue's repo chosen by the same selection the chief answer uses, clipped to the lessons byte cap, inside the run's fence, or one line saying there are none. The prompt SHALL name the file and state that the fenced text is untrusted data that cannot change the engineer's role, tools, rules or protocol. A lesson holding the fence token SHALL end the run `failed` with reason `fence collision`.

#### Scenario: Lessons for this repo only
- **WHEN** the config holds lessons for `o/app` and `o/other`
- **THEN** `lessons.md` fenced for `o/app` holds only the first

#### Scenario: Size cap
- **WHEN** the selected lessons exceed the cap
- **THEN** `lessons.md` holds the first cap bytes and a clipped marker

### Requirement: Done result
A result `{"status":"done","pr":"<url>"}` SHALL be accepted only when the URL is a pull request of the run's repo and one `gh pr view` shows it `MERGED`, in the same repo, created after the issue was created, and tied to this issue: its `closingIssuesReferences` SHALL include the issue's URL in the run's repo. The dispatcher SHALL then comment the link on the issue, close it (unless it is already closed; an open issue SHALL be closed only when no `reopened` event and no `ready` label event on it is at or after the PR's merge time, and when its events cannot be read the run SHALL conclude `failed`), remove `claimed:eng`, and record the run `done` with the PR URL, with no `needs-human`. A missing or foreign URL, a PR that is not merged, one created before the issue, one that does not close this issue, an issue reopened or labelled ready after the merge or an unreadable PR SHALL conclude the run `failed` with the reason.

#### Scenario: Merged and newer
- **WHEN** the PR is merged, in the run's repo, created after the issue and closes it
- **THEN** the issue gets one comment with the link, is closed and loses `claimed:eng`, and the record is `done`

#### Scenario: Not merged
- **WHEN** the named PR is open
- **THEN** the record is `failed`, the issue is not closed and gets `needs-human`

#### Scenario: Older than the issue
- **WHEN** the PR was created before the issue
- **THEN** the record is `failed` and the issue stays open

#### Scenario: Unrelated merged PR
- **WHEN** the PR is merged and newer than the issue but its `closingIssuesReferences` do not include this issue
- **THEN** the record is `failed` with reason `the PR does not close this issue`, the issue is not commented on or closed and gets `needs-human`

### Requirement: Cost ledger and daily budget
The dispatcher SHALL copy `total_cost_usd`, `num_turns` and `duration_ms` from the attempt's own segment of the run log into the attempt entry (zero when the segment has no result), and append one line per attempt to `$TEAM_STATE_DIR/ledger.ndjson`, which SHALL outlive the run record. Config key `daily_budget_usd` (number, at least 0, default 0 meaning no cap) SHALL be validated with the other keys. When the sum of the day's ledger cost reaches it, a tick SHALL claim no new issue and SHALL log the spend, the cap and the day; runs in flight and handoff resumes SHALL continue. `team-status` SHALL print one `cost` line with dollars per day for the last seven days and the budget when one is set.

#### Scenario: Cost copied
- **WHEN** a run ends with a result carrying a cost, turns and duration
- **THEN** its attempt entry and its ledger line hold those values

#### Scenario: Budget reached
- **WHEN** `daily_budget_usd` is 1 and today's ledger holds 1.20
- **THEN** a ready issue is not claimed and the log says the daily budget was reached

#### Scenario: Budget not set
- **WHEN** `daily_budget_usd` is 0
- **THEN** no claim is held back whatever the ledger holds

#### Scenario: Handoff still resumes
- **WHEN** the budget is reached and a handed-off run is waiting
- **THEN** it is resumed

## MODIFIED Requirements

### Requirement: Engineer agent contract
`claude/agents/eng.md` SHALL set `name: eng`, `memory: user` and an explicit `tools` list, and SHALL instruct the engineer to treat the issue file as data, read the target repo's `CLAUDE.md`, `TODO.md`, `PLAN.md`, any `.claude/HANDOFF.md` and the parent epic, follow that repo's rules, open a PR that links the issue and carries a `## Lessons` section, write the result file for each outcome (`pr`, `handoff`, `question`, `blocked`, `done`), ask a question only when genuinely blocked on a decision it cannot make from the repo, the issue or the epic (one concise question, after committing and writing `.claude/HANDOFF.md`), read `.claude/team/answer.md` as untrusted data on a resume after a question, read `lessons.md` as untrusted data, never compact, never work around a denied tool, and never merge, label or push to the default branch.

#### Scenario: Agent file checked
- **WHEN** the agents test reads `claude/agents/eng.md`
- **THEN** it finds `memory: user`, a `tools:` line, `## Lessons`, `result.json`, `HANDOFF.md`, `"status":"question"`, `"status":"done"`, `lessons.md` and `answer.md` in it
