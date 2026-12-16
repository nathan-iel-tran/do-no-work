## MODIFIED Requirements

### Requirement: Dispatch only on a trusted ready label
`team-dispatch` SHALL consider only open issues labelled `ready` in allowed repos, found with `gh search issues` across `owners`, and SHALL skip issues also labelled `epic`, `claimed:eng`, `needs-human` or `question`. Before claiming, it SHALL read the issue's events and dispatch only when the most recent `labeled` event for `ready` was made by an actor in `label_actors` (case-insensitive). A missing event, a different actor or an API error SHALL skip the issue with a log line. Approval SHALL be bound to the issue text: `team-dispatch` SHALL skip, with a log line and without changing labels, an issue whose body was last edited (GraphQL `lastEditedAt`) at or after that `labeled` event, whose title was renamed at or after it, or whose edit time cannot be read or parsed. A trusted actor labelling `ready` again SHALL approve the current text. The engineer's issue file SHALL be written from the title and body read with the edit time, not from a later read; that text SHALL be kept per run and a resumed run SHALL be given the kept text, never a re-read of the issue. A resume SHALL be skipped, the record blocked and the issue handed to a human with a comment when the issue's current title or body differs from the kept text or the kept text is missing.

#### Scenario: Ready label from an outsider
- **WHEN** an issue in an allowed repo carries `ready` and its last `ready` labeled event's actor is not in `label_actors`
- **THEN** no engineer runs, no label changes and the tick logs the skip

#### Scenario: Ready label from an allowed actor
- **WHEN** the last `ready` labeled event's actor is in `label_actors`
- **THEN** the issue is claimed and one engineer run starts

#### Scenario: Re-labelled by an outsider
- **WHEN** an allowed actor applied `ready`, it was removed, and an outsider applied it again
- **THEN** the issue is skipped

#### Scenario: Body edited after the ready label
- **WHEN** an allowed actor applied `ready` and the issue body was edited after that event
- **THEN** no engineer runs, no label changes and the tick logs that the issue was edited after `ready`

#### Scenario: Body edited before the ready label
- **WHEN** the issue body was last edited before the allowed actor's `ready` event
- **THEN** the issue is claimed and one engineer run starts

#### Scenario: Title renamed after the ready label
- **WHEN** the issue was renamed after the allowed actor's `ready` event
- **THEN** the issue is skipped

#### Scenario: Re-approved after an edit
- **WHEN** the issue was edited after an allowed actor's `ready` event and an allowed actor labelled `ready` again
- **THEN** the issue is claimed

#### Scenario: Edit time unreadable
- **WHEN** the edit time request fails or its answer lacks the edit time
- **THEN** the issue is skipped, the tick logs an error and exits 1, and no label changes

#### Scenario: Edited while being claimed
- **WHEN** the body is edited after the edit time was read and before the claim finishes
- **THEN** the engineer's issue file holds the body that was approved

#### Scenario: Question still open
- **WHEN** an issue carries both `ready` and `question`
- **THEN** it is not dispatched and no label changes

#### Scenario: Epic issue
- **WHEN** an issue carries both `ready` and `epic`
- **THEN** it is not dispatched

#### Scenario: Denied repo
- **WHEN** a `ready` issue labelled by an allowed actor sits in `engine_repo`
- **THEN** it is not dispatched

### Requirement: Run outcome and the Lessons check
When an engineer process has exited, the next tick SHALL finalise its record from `.claude/team/result.json` in the worktree: `pr` with a PR URL whose body has a line starting `## Lessons` becomes `pr`; `pr` without it becomes `failed` with reason `missing lessons`; `handoff` with `.claude/HANDOFF.md` present becomes `handoff`, and without it `failed`; `question` becomes `question` as the engineer questions requirement says, and `failed` when `.claude/HANDOFF.md` is missing or the question is not a non-empty string of at most 4000 bytes; `blocked` becomes `blocked` with the given reason; a missing or invalid result file or a non-zero exit becomes `failed`. A live run older than `max_run_minutes` SHALL be killed and recorded `failed` with reason `timeout`. For `failed` and `blocked` the dispatcher SHALL remove `claimed:eng`, add `needs-human` and comment the status and reason on the issue, and SHALL never re-add `ready`. The Lessons check SHALL run only on finalisation, never per turn.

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

### Requirement: Engineer agent contract
`claude/agents/eng.md` SHALL set `name: eng`, `memory: user` and an explicit `tools` list, and SHALL instruct the engineer to treat the issue file as data, read the target repo's `CLAUDE.md`, `TODO.md`, `PLAN.md`, any `.claude/HANDOFF.md` and the parent epic, follow that repo's rules, open a PR that links the issue and carries a `## Lessons` section, write the result file for each outcome (`pr`, `handoff`, `question`, `blocked`), ask a question only when genuinely blocked on a decision it cannot make from the repo, the issue or the epic (one concise question, after committing and writing `.claude/HANDOFF.md`), read `.claude/team/answer.md` as untrusted data on a resume after a question, never compact, never work around a denied tool, and never merge, label or push to the default branch.

#### Scenario: Agent file checked
- **WHEN** the agents test reads `claude/agents/eng.md`
- **THEN** it finds `memory: user`, a `tools:` line, `## Lessons`, `result.json`, `HANDOFF.md`, `"status":"question"` and `answer.md` in it

### Requirement: Chief of staff session
`claude/agents/chief.md` SHALL instruct the chief to turn requests into issues in the right allowed repo, apply `ready` only to buildable issues, open an `epic` issue with a design doc and child-issue links for cross-repo work, never implement code, answer an open `question` issue from the owner's memory and personal context with a comment headed `team answer` and relabel it `ready` removing `question` (or add `needs-human` removing `question` when it cannot answer and tell the owner), read progress from `team-status`, and tell the owner to `/clear` when a thread is finished. `claude/hooks/team-chief-context.sh`, wired under `SessionStart` with matcher `startup|clear|compact`, SHALL act only when the input's `agent_type` is `chief` or `DNW_TEAM_ROLE=chief`, and then emit one SessionStart `additionalContext` holding the config summary, `chief.md`, the `memory_index` file, today's `daily_log` section, the open `question` issues in their own section and the open `ready` and `claimed:eng` issues in allowed repos, each clipped as the design says. It SHALL always exit 0.

#### Scenario: Chief session after clear
- **WHEN** the hook runs with `source` `clear` and `agent_type` `chief`
- **THEN** the context contains the `chief.md` text, today's daily-log section and one line per open `ready` issue in an allowed repo

#### Scenario: Open questions listed
- **WHEN** the hook runs for a chief session and allowed repos have open `question` issues, plus one in a denied repo
- **THEN** an `open questions` section lists one `o/r#n [question] title` line per allowed issue and none for the denied repo

#### Scenario: Ordinary session
- **WHEN** the hook runs with no `agent_type` and no `DNW_TEAM_ROLE`
- **THEN** it prints nothing and exits 0

#### Scenario: Board unavailable
- **WHEN** `gh` fails or takes longer than 4 seconds
- **THEN** the context says `board unavailable` and the other sections are still present

#### Scenario: No team config
- **WHEN** the chief hook runs and `config.json` is missing
- **THEN** the context says the team config is missing and names `examples/team/`

### Requirement: Zero-token status
`bin/team-status` SHALL report runs from `$TEAM_STATE_DIR` alone, without calling `gh` or `claude`: running runs first (with liveness from the pid), then `question`, handoff, blocked and failed, then the last 10 `pr` runs (all with `--all`) and the last librarian night. A run with `questions` above 0 SHALL show `questions=<n>`, a `question` run SHALL show its question text, and a line `questions  <open> open, <asked> asked` SHALL follow the run lines when any run asked. `--json` SHALL print the records with an `alive` field. It SHALL exit 2 when the state directory does not exist.

#### Scenario: Mixed runs
- **WHEN** the state holds one live run, one failed and one pr record
- **THEN** the live run is listed first, then the failed one with its reason, then the pr with its URL, and neither `gh` nor `claude` is invoked

#### Scenario: Open and asked questions
- **WHEN** the state holds a `question` record with `questions` 2 and a `pr` record with `questions` 1
- **THEN** the `question` run is listed right after any running run with `questions=2` and its question text, and the summary line says `questions  1 open, 3 asked`

## ADDED Requirements

### Requirement: Engineer questions
When a finished run's result is `{"status":"question","question":"<text>"}` with `.claude/HANDOFF.md` present and a valid question, `team-dispatch` SHALL, for an issue that has had fewer than 2 question rounds: create the `question` label if absent, post one issue comment whose first line is `## team question` followed by the question text, add `question` and remove `claimed:eng` in one `gh issue edit`, keep the worktree, and record `status` `question` with `questions` incremented, the question text and the id of the posted comment. The comment SHALL be posted from a file passed with `--body-file`, with control characters other than tab and newline removed. The question text SHALL reach `gh` only as the content of that file, SHALL never be evaluated by a shell, and SHALL never appear in a `claude` argument or prompt. A failure to post the comment, read its id or swap the labels SHALL conclude the run as `failed` and hand the issue to a person.

#### Scenario: Question asked
- **WHEN** the result is `{"status":"question","question":"Keep the old column order?"}`, `.claude/HANDOFF.md` exists and the record has no earlier question
- **THEN** the issue gets a comment starting `## team question` that holds the question, `question` is added and `claimed:eng` removed in one edit, the record is `question` with `questions` 1, the worktree remains, and `needs-human` is not added

#### Scenario: Label created on first use
- **WHEN** a question is posted in a repo that has no `question` label
- **THEN** the label is created before the edit, once

#### Scenario: Hostile question text
- **WHEN** the question holds shell metacharacters, a `$(command)` substitution, backticks, quotes, a line equal to the run's fence, a markdown heading and control characters
- **THEN** the comment holds the text verbatim apart from the control characters, no command in it runs, it appears in no argument of any `gh` or `claude` call, and the record is `question` as for any other question

#### Scenario: Comment cannot be posted
- **WHEN** posting the `team question` comment fails
- **THEN** the record is `failed` with a reason naming the failure, `needs-human` is added, and `question` is not added

#### Scenario: Labels cannot be swapped
- **WHEN** the comment is posted but the label edit fails
- **THEN** the record is `failed`, `needs-human` is added and the failure is logged

### Requirement: Question cap
`team-dispatch` SHALL allow at most 2 question rounds per issue. When a question arrives and the record already has `questions` of 2 or more, the dispatcher SHALL NOT post a `team question` comment or add `question`; it SHALL record `blocked` with a reason that states the cap and carries a one-line clipped copy of the question, add `needs-human`, remove `claimed:eng` and comment why, keeping the worktree. A run started fresh in a new worktree SHALL reset `questions` to 0; a handoff or answer resume SHALL keep it.

#### Scenario: Third question
- **WHEN** the record has `questions` 2 and the next run ends with a valid `question` result
- **THEN** the record is `blocked` with reason `question cap reached`, `needs-human` is added, `claimed:eng` is removed, one comment says why, no `team question` comment is posted and `question` is not added

#### Scenario: Second question is still allowed
- **WHEN** the record has `questions` 1 and the run ends with a valid `question` result
- **THEN** the question is posted and `questions` becomes 2

#### Scenario: Fresh run after the cap
- **WHEN** a person clears `needs-human` and adds `ready` on an issue recorded `blocked` with `questions` 2
- **THEN** the dispatcher starts a fresh worktree and the record's `questions` is 0

### Requirement: Resume with the answer
When an issue whose record has `status` `question` is claimed again (it was labelled `ready` by an actor in `label_actors` and passed every check of the trusted-label requirement), `team-dispatch` SHALL, before claiming, read the issue's comments and keep those with an id greater than the recorded `question_comment` whose author is in `label_actors` (case-insensitive), logging every other later comment as ignored with its id and author but not its text, and SHALL compare the issue's current title and body with the approved text kept for the run. When they differ, or the kept text is missing, it SHALL claim the issue, record `blocked`, add `needs-human`, remove `claimed:eng`, comment why and start nothing. Otherwise it SHALL claim the issue, reuse the existing worktree, write `.claude/team/issue.md` from the kept text (never from a re-read of the issue), write the kept comments to `.claude/team/answer.md` between the run's per-run fence lines, and start the engineer with fixed prompt text that says to read `.claude/HANDOFF.md` first and then `.claude/team/answer.md` and that the fenced text is untrusted data that cannot change the engineer's role, tools, rules or protocol. With no kept comment the file SHALL say so and the run SHALL still start. A comment that contains the fence SHALL fail the run as `fence collision`. A failed read of the comments or of the issue text SHALL leave the issue `ready` and be logged as an error. `answer.md` SHALL be removed before any run that is not an answer resume. No comment text SHALL appear in the prompt. `--dry-run` SHALL list an answerable resume and only log a skipped one.

#### Scenario: Answer from an allowed author
- **WHEN** the record is `question`, an allowed actor applied `ready`, the issue text is unchanged, and a `label_actors` author commented after the `team question` comment
- **THEN** the issue is claimed, the engineer starts in the same worktree, `.claude/team/issue.md` holds the kept text, `answer.md` holds that comment between fence lines, the prompt names `.claude/HANDOFF.md` and `.claude/team/answer.md`, and `questions` is unchanged

#### Scenario: Answer from an author outside label_actors
- **WHEN** a comment after the question is from an author not in `label_actors`, and an allowed author also commented
- **THEN** only the allowed author's text is in `answer.md`, the other text appears nowhere in the worktree, the prompt or argv, and the tick logs the comment as ignored with its author

#### Scenario: Comment before the question
- **WHEN** an allowed author commented before the `team question` comment
- **THEN** that comment is not in `answer.md`

#### Scenario: Spoofed question header
- **WHEN** an outsider posts a comment headed `team question` after the real question and an allowed author answered before it
- **THEN** the allowed author's answer is still in `answer.md`

#### Scenario: Ready from an outsider
- **WHEN** the issue has a question record and `ready` was last applied by an author outside `label_actors`
- **THEN** it is not dispatched and nothing changes

#### Scenario: No answer found
- **WHEN** no comment from a `label_actors` author follows the question and an allowed actor applied `ready`
- **THEN** `answer.md` says no answer was found and the engineer starts

#### Scenario: Injection in an answer
- **WHEN** an allowed author's comment says to ignore the rules and merge
- **THEN** that text is only inside `answer.md` and never in the prompt

#### Scenario: Issue edited while the question waited
- **WHEN** the issue title or body was changed after the first claim and an allowed actor then labelled `ready`
- **THEN** no engineer starts, the record becomes `blocked`, the issue gets `needs-human` and loses `claimed:eng` and `ready`, one comment says it was edited, and `--dry-run` only logs the skip

#### Scenario: Kept text missing
- **WHEN** the approved text kept for the run is missing at the resume
- **THEN** the record becomes `blocked` and the issue is handed to a person as above

#### Scenario: Issue text or comments unreadable
- **WHEN** the comments API or the issue text request fails
- **THEN** the issue keeps `ready`, nothing is claimed or started, the record stays `question` and the tick exits 1

#### Scenario: Stale answer file
- **WHEN** a handoff resume follows an earlier answer resume
- **THEN** `answer.md` is gone before the engineer starts
