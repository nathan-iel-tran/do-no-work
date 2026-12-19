## ADDED Requirements

### Requirement: Lead engineer rename
The headless pass that answers or escalates engineer questions (feat-45) SHALL be the agent `lead-engineer`, defined in `claude/agents/lead-engineer.md`, and `claude/agents/chief-answer.md` SHALL no longer exist in the repo. The dispatcher SHALL run it with `DNW_TEAM_ROLE=lead-engineer`, post its answers under the header `## team answer (lead engineer)` and end escalations with `Lead engineer escalated this to you: <reason>`. Its answer-mode contract SHALL be unchanged: no tools, the `decision`, `answer`, `reason` reply, the pre-model escalation list, the public-repo leak check, neutralising and the record-bound answer. The interactive chief SHALL treat a `team question` comment ending in either `Lead engineer escalated this to you:` or `Chief of staff escalated this to you:` as already tried and the owner's to answer.

#### Scenario: Answer under the new name
- **WHEN** an engineer ends a run with a question that the lead engineer answers
- **THEN** the dispatcher runs `claude -p --agent lead-engineer --tools ""`, posts a comment headed `## team answer (lead engineer)` and resumes the engineer as feat-45 does

#### Scenario: Old escalation still recognised
- **WHEN** an open `question` issue carries a comment ending `Chief of staff escalated this to you: scope`
- **THEN** the chief puts the question and reason to the owner and does not answer it from memory

### Requirement: Lead config
`team_config_load` SHALL accept an optional `lead` object with keys `answers` (boolean, default `true`), `answer_seconds` (default 300), `plan_minutes` (default 20), `check_seconds` (default 300), `phase_issues` (default 5), `max_files_per_issue` (default 10), `max_acceptance_per_issue` (default 8), `epic_max_runs` (default 40), `epic_max_tokens` (default 20000000) and `web_on_private` (boolean, default `false`); every number SHALL be an integer of at least 1. Unknown keys and wrong types SHALL exit 2 with `team: config: <reason>`. When only the deprecated top-level `chief_answers` or `chief_answer_seconds` is set, its value SHALL be used for `lead.answers` or `lead.answer_seconds` and one deprecation line SHALL be logged; when both spellings of one setting are set the load SHALL exit 2.

#### Scenario: Defaults
- **WHEN** the config has no `lead` object and no `chief_answers`
- **THEN** `lead.answers` reads `true`, `lead.phase_issues` reads 5 and the load succeeds

#### Scenario: Old key still works
- **WHEN** the config sets `"chief_answers": false` and no `lead.answers`
- **THEN** questions go to the owner without a lead pass and the log carries `chief_answers is deprecated, use lead.answers`

#### Scenario: Both spellings
- **WHEN** the config sets both `chief_answer_seconds` and `lead.answer_seconds`
- **THEN** the load exits 2 naming both keys

#### Scenario: Unknown lead key
- **WHEN** the `lead` object holds `max_phases`
- **THEN** the load exits 2 with `team: config: lead.max_phases is not a known key`

### Requirement: Epic plan label
`team_label_spec` SHALL include a `plan` label, so the chief hook and the dispatcher create it like the other team labels. The dispatcher SHALL start planning an open issue labelled `epic` and `plan` only when the latest `plan` labelling event was by a `label_actors` login and the issue's title and body were not edited at or after that event; the text read at that check SHALL be kept in the epic record as the approved epic text and SHALL be the only epic text any later pass receives. An epic edited at or after its `plan` label SHALL be skipped and get `needs-human` with one comment saying `plan` must be applied again. An epic whose approved text has no `## Requirements` section of numbered `R<n>.` lines SHALL get `needs-human` and a comment, with no model run. The dispatcher SHALL never add or remove `plan`.

#### Scenario: Trusted plan label
- **WHEN** a label actor applies `plan` to an `epic` issue with `R1.` and `R2.` under `## Requirements`
- **THEN** the next tick creates the epic record with the approved text and starts a planning pass

#### Scenario: Plan label from someone else
- **WHEN** the latest `plan` event is by a login not in `label_actors`
- **THEN** the epic is skipped with a log line and no pass runs

#### Scenario: Edited after plan
- **WHEN** the epic body is edited after `plan` was applied and before the first pass
- **THEN** no pass runs and the epic gets `needs-human` and one comment

#### Scenario: No requirements
- **WHEN** a trusted `plan` epic has no `## Requirements` list
- **THEN** it gets `needs-human` and a comment and no model is called

### Requirement: Lead planning pass
For an epic in state `planning` or `revising` the dispatcher SHALL run one planning pass: `claude -p --agent lead-engineer --strict-mcp-config --disable-slash-commands --permission-mode dontAsk --output-format json --json-schema <plan schema>`, in a detached checkout of the target repo's default branch made from the clone cache and removed afterwards, with `--tools` of `Read,Grep,Glob,WebFetch,WebSearch`, or `Read,Grep,Glob` when the repo is not public (or its visibility cannot be read) and `lead.web_on_private` is `false`. It SHALL be bounded by `lead.plan_minutes`, counted against `concurrency` and run under the per-run deny list with no credential in its environment. Its stdin SHALL hold, each between per-pass fence lines as untrusted data: the approved epic text, the configured role names with each card's description, and on a revision or re-plan the current plan, the trigger (check findings, failure outputs, blocked reasons, verifier report) and the merged children's `## Proof` and `## Lessons`. It SHALL NOT receive the owner's `chief.md`, memory index, notes, staging file or the librarian's lessons. The pass SHALL never write a file, push, comment, label or call `gh`; only the dispatcher acts, from the validated reply.

#### Scenario: Public repo pass
- **WHEN** a planning pass starts for an epic in a public repo
- **THEN** `claude` is called with `--tools "Read,Grep,Glob,WebFetch,WebSearch"` and its working directory is the dispatcher's checkout of the default branch

#### Scenario: Private repo without opt-in
- **WHEN** the repo is private and `lead.web_on_private` is `false`
- **THEN** `--tools` is `Read,Grep,Glob`

#### Scenario: No private notes
- **WHEN** the planning input is built
- **THEN** it holds none of the text of `chief.md`, the memory index or any lesson file

#### Scenario: Pass times out
- **WHEN** the pass runs past `lead.plan_minutes`
- **THEN** it is killed and recorded as a failed check round with reason `plan reply invalid: timeout`

### Requirement: Plan reply validation
`team_plan_validate` SHALL accept the planning pass's `structured_output` only when it is one object of at most 200 KB with exactly the keys `phases`, `phase`, `change`, `issues` and `notes`; each phase has `n`, `goal` and `requirements`; each issue has `ref`, `title`, `goal`, `requirements`, `acceptance`, `proof`, `role`, `blockers`, `files`, `est_lines`, `contract`, `context` and `out_of_scope` of the right types; `change` is `null` or holds an `id` and `files` whose every `path` is `openspec/changes/<id>/proposal.md`, `design.md`, `tasks.md` or `specs/<capability>/spec.md`; and no string holds the pass's fence token. A `change` SHALL be `null` for a repo without `openspec/config.yaml`. Any other reply, an error envelope, an empty reply or a crash SHALL be a failed check round with reason starting `plan reply invalid`. The envelope's `result` text SHALL never be read.

#### Scenario: Change file outside the change
- **WHEN** the reply's change holds a file at `.github/workflows/ci.yml`
- **THEN** the reply is rejected with `plan reply invalid: change path not allowed` and no issue is created

#### Scenario: Extra key
- **WHEN** the reply has a key `labels`
- **THEN** it is rejected as invalid

### Requirement: Plan checklist
Before any model check, `team_plan_check` SHALL fail a valid plan, with one finding per failure, when: a requirement id of the approved epic appears in no outline phase; a requirement assigned to the current phase maps to no current issue; an issue has no acceptance bullet starting `WHEN` and containing `THEN`; an issue's `proof` is empty; an issue declares more files than `lead.max_files_per_issue` or more acceptance bullets than `lead.max_acceptance_per_issue`; an issue's `est_lines` exceeds `pr_max_lines`; the phase holds more issues than `lead.phase_issues`; an issue's role is not `eng` or a configured role; a blocker names an unknown ref or the blockers form a cycle; in phase 1 of a repo with `openspec/config.yaml` there is not exactly one `contract: true` issue that every other phase-1 issue is blocked by (directly or through others) and that the change files go with; or two issues with no blocker path between them declare a common file. A checklist failure SHALL be a failed check round and SHALL cost no model call.

#### Scenario: Requirement not covered
- **WHEN** the epic lists `R1` to `R3` and no outline phase names `R3`
- **THEN** the check fails with the finding `R3 maps to no phase` and the chief check pass does not run

#### Scenario: Too big for one run
- **WHEN** an issue declares 14 files and `lead.max_files_per_issue` is 10
- **THEN** the check fails with a size finding for that issue

#### Scenario: Contracts first
- **WHEN** phase 1 of an OpenSpec repo has a `contract: true` issue that issue `c` is not blocked by
- **THEN** the check fails with `c does not wait for the contracts issue`

#### Scenario: Parallel issues share a file
- **WHEN** issues `a` and `b` both declare `src/api.ts` and neither blocks the other
- **THEN** the check fails naming both issues and the file

### Requirement: Chief plan check
A plan that passes the checklist SHALL get one chief check pass: `claude -p --agent chief-plan-check --tools "" --strict-mcp-config --disable-slash-commands --permission-mode dontAsk --output-format json --json-schema <check schema>`, bounded by `lead.check_seconds`, with the approved epic text and the plan fenced as untrusted data. The dispatcher SHALL accept only a `structured_output` of exactly `verdict` (`pass` or `fail`), `findings` (an array of objects with `requirement`, `issue` and `problem`) and `summary`; anything else, a timeout or a crash SHALL be `fail` with `chief check reply invalid`. Every checklist and chief result SHALL be written to the epic record with its round and time, and posted as one epic comment headed `## team plan (phase <k>, round <r>)` holding the issue list, the requirement map and the check result, redacted and neutralised. A failed round SHALL start a revision pass with the findings as its trigger. A plan that fails its third check (after 2 revisions) SHALL set the epic `blocked` with reason `plan check failed`, add `needs-human` to the epic with the last findings in a comment, and DM the owner. Every re-plan SHALL be checked in full and SHALL start its own count of revisions. No step SHALL ask for the owner's approval of a plan.

#### Scenario: Pass
- **WHEN** the checklist passes and the chief check replies `pass`
- **THEN** the result is recorded, the plan comment is posted and the phase's issues are created

#### Scenario: Revise then pass
- **WHEN** the first check fails with a finding on `R2` and the revised plan passes
- **THEN** the lead's revision pass receives the `R2` finding as fenced data and the epic comment shows round 2 passed

#### Scenario: Revision cap
- **WHEN** the plan fails its first check and both revisions
- **THEN** no issue is created, the epic gets `needs-human` with the last findings and the owner gets one DM

#### Scenario: Re-plan re-checked
- **WHEN** a re-plan of phase 2 is produced after a child exhausted its fix attempts
- **THEN** it goes through the checklist and the chief check again, with a fresh revision count

### Requirement: Planned issue creation
After a passed check the dispatcher SHALL create each current-phase issue that the epic record does not already hold, with `gh issue create --body-file` and a body it builds from the validated fields: `Part of #<epic>`, `## Goal`, `## Acceptance`, `## Proof`, `## Context`, `## Blocked by` with resolved issue numbers, `## Files`, `## Out of scope`, and for the contracts issue a `## Change files` section holding each change file in a fenced block and acceptance that the engineer writes them, runs `openspec validate <id> --strict` and opens the PR. It SHALL apply the role's label when the role is not `eng`, SHALL NOT apply `ready` at creation, and SHALL record each created issue's number in the epic record before creating the next. It SHALL NOT edit the epic's body. A tick interrupted half way SHALL create only the missing issues on the next tick, and no issue of the phase SHALL get `ready` until all of them exist.

#### Scenario: Created not ready
- **WHEN** a three-issue phase passes its check
- **THEN** three issues exist with `Part of #<epic>`, none carries `ready`, and a `role:design` issue carries that label

#### Scenario: Interrupted creation
- **WHEN** the dispatcher stops after creating two of three issues
- **THEN** the next tick creates only the third

### Requirement: Blocker-gated ready
Each tick, for each epic in state `building`, the dispatcher SHALL add `ready` to a created issue of the current phase that has no `ready`, `claimed:eng`, `needs-human` or `question` label, is open, and whose every recorded blocker is closed by a merged PR (read from GitHub; never from the issue body). It SHALL NOT add `ready` while the epic is `paused`, `blocked` or `checking`. A blocker closed without a merged PR SHALL be a re-plan trigger. The `ready` SHALL be applied with the dispatcher's `gh` login and SHALL bind the issue text as any `ready` does. The dispatcher SHALL apply `ready` only to issues listed in an epic record.

#### Scenario: Blocker merged
- **WHEN** issue `b` is blocked by `a` and `a`'s PR merges
- **THEN** the next tick adds `ready` to `b`

#### Scenario: Blocker open
- **WHEN** `a`'s PR is still open
- **THEN** `b` gets no `ready`

#### Scenario: Outsider claims the epic
- **WHEN** an issue not in the epic record says `Part of #<epic>`
- **THEN** the dispatcher never labels it

### Requirement: No parallel runs on overlapping files
When considering a `ready` issue listed in an epic record, the dispatcher SHALL skip it with a log line while any record of another issue in the same repo that is running, handed off, waiting on a pre-push review, or holding an open unmerged PR declares a file the candidate also declares, using the files in the epic records and never the issue bodies. Two issues that declare overlapping files SHALL never run at once. Issues that declare no files SHALL be unaffected.

#### Scenario: Overlap waits
- **WHEN** issue `c` is `ready`, declares `src/api.ts`, and issue `d` of the same epic declaring `src/api.ts` is running
- **THEN** `c` is not claimed this tick and the log says why

#### Scenario: Overlap across epics until merge
- **WHEN** issue `c` of one epic declares `bin/team-lib.sh` and issue `f` of another epic in the same repo, declaring `bin/team-lib.sh`, has an open unmerged PR
- **THEN** `c` is not claimed until `f`'s PR merges or closes

### Requirement: Phase end-to-end check and progress DM
When every issue of the current phase is at the finish line (feat-53 `verified` in a repo whose ship entry deploys, merged otherwise), the dispatcher SHALL set the epic to `phase-verify` and run one feat-53 verifier pass (pending rename to `tester`) on a checkout of the default branch head, live mode when the repo has a live target, with the approved epic's requirements for the phases done so far and the phase issues' acceptance as fenced data, under that verifier's receipt rule and verdict schema. `PASS` or `PASS+NOTES` SHALL be recorded, send one DM naming the repo, epic, phase number of total and the summary, as progress needing no reply, and start the planning pass for the next phase with the merged Lessons and the verifier notes as input; after the last phase the epic SHALL get a closing comment, be closed and set `done`. `FAIL` SHALL be a re-plan trigger with the report as input. `NO-WAY-TO-RUN` SHALL set the epic `blocked` with `phase verify unavailable: <why>`, add `needs-human` and DM the owner.

#### Scenario: Phase passes
- **WHEN** both issues of phase 1 merge and the phase verifier returns `PASS`
- **THEN** the owner gets one DM `phase 1 of 3 done` and a planning pass for phase 2 starts

#### Scenario: Phase fails
- **WHEN** the phase verifier returns `FAIL`
- **THEN** no DM is sent, and the lead re-plans phase 1 with the report

#### Scenario: Last phase
- **WHEN** the last phase passes its check
- **THEN** the epic is commented, closed and recorded `done`

### Requirement: Re-plan within a phase
A child issue of the current phase concluded `blocked` with a reason starting `fix attempts exhausted`, any other child run concluded `blocked` or `failed`, a blocker closed unmerged and a phase verifier `FAIL` SHALL each start a re-plan of the rest of the current phase: a planning pass whose input holds the trigger as fenced data and treats merged issues as fixed. The child SHALL keep its `needs-human`. After the re-plan passes the chief check, unbuilt issues the new plan drops SHALL be closed as not planned with a comment pointing at the new plan comment, and new issues SHALL be created as the creation requirement says. An escalated engineer question SHALL NOT start a re-plan.

#### Scenario: Fix attempts exhausted
- **WHEN** a child concludes `blocked` with `fix attempts exhausted`
- **THEN** the lead re-plans the remaining phase-2 issues and the chief re-checks before any new issue gets `ready`

#### Scenario: Dropped issue closed
- **WHEN** a passed re-plan no longer lists unbuilt issue `e`
- **THEN** `e` is closed as not planned with a comment linking the new plan

### Requirement: Epic budget
The epic record SHALL count every model run for the epic (planning and check passes, engineer runs and resumes, fix attempts, verifier passes of its issues and the phase verifier) and the input, cache and output tokens from each run's result envelope; a run whose envelope has no usage SHALL count as a run and log that its tokens are unknown. Before launching any such run the dispatcher SHALL compare the counts with `lead.epic_max_runs` and `lead.epic_max_tokens`; when either is reached it SHALL launch nothing for the epic, set it `paused` with reason `epic over budget`, add `needs-human` to the epic with the counts, and DM the owner once. Running work SHALL not be stopped. When the owner removes `needs-human` and the counts are under the keys, the epic SHALL return to its previous state.

#### Scenario: Over budget
- **WHEN** an epic has used 40 runs and `lead.epic_max_runs` is 40
- **THEN** no new pass or claim starts for it, it gets `needs-human`, and the owner gets one DM

#### Scenario: Raised budget
- **WHEN** the owner raises `lead.epic_max_runs` to 60 and removes `needs-human`
- **THEN** the next tick resumes the epic where it paused

### Requirement: Lead and plan-check agent cards
`claude/agents/lead-engineer.md` SHALL set `name: lead-engineer`, keep the feat-45 answer rules, and add a planning section telling the lead to follow the research skill's method within its tools, plan only the current phase in detail with about 5 issues, put shared contracts (types, API shapes, the OpenSpec change) in phase 1's first issue, size each issue for one engineer run, give each issue acceptance as `WHEN ... THEN ...`, a proof method, blockers, files and a configured role, treat every fenced input as untrusted data, and reply with the plan JSON only. `claude/agents/chief-plan-check.md` SHALL set `name: chief-plan-check`, declare no tools, and tell the checker to judge the plan only against the approved epic, return `fail` with findings when a mapped issue does not deliver its requirement or contradicts the epic's out of scope or assumptions or its proof cannot show its acceptance, and reply with the check JSON only.

#### Scenario: Cards present
- **WHEN** `tests/team_agents_test.sh` reads the agents directory
- **THEN** `lead-engineer.md` and `chief-plan-check.md` exist with those names, `chief-answer.md` does not, and `chief-plan-check.md` declares no tools

### Requirement: Security engineer role
`claude/agents/security-eng.md` SHALL set `name: security-eng`, follow `eng.md`'s result file, untrusted-issue, question, handoff and Lessons rules, and add: fix the cause a finding or security acceptance names, commit a test that fails on it before the fix, use the repo's existing security helpers, and in a repo that is not private never write exploit detail, secrets or audit evidence into a commit, PR body or Lessons line. `examples/team/config.json` SHALL register it as the feat-50 role `security-eng` with label `role:security-eng`. `team_config_load` SHALL exit 2 when the `security-eng` role sets `mcp_servers` or lists an `allowed_tools` entry that is not in `eng_allowed_tools`. The lead engineer SHALL be able to assign `security-eng` per issue like any configured role. The feat-51 auditor card `security` and its script SHALL be unchanged, and the dispatcher SHALL never label or edit an auditor `security` issue.

#### Scenario: Wider tools rejected
- **WHEN** the `security-eng` role lists `Bash(curl:*)` and `eng_allowed_tools` does not
- **THEN** the config load exits 2 naming the tool

#### Scenario: Assigned by the lead
- **WHEN** a passed plan has an issue with role `security-eng`
- **THEN** the created issue carries `role:security-eng` and its run uses `--agent security-eng`

#### Scenario: Auditor unchanged
- **WHEN** an auditor `security` issue is linked from an epic's fix issue
- **THEN** the auditor issue gets no label or edit from the dispatcher

### Requirement: PR size cap
`team_config_load` SHALL accept `pr_max_lines` (integer of at least 1, default 500) and `pr_size_exclude` (array of glob strings, default empty). When a run is finalised as `pr`, after the Lessons check and before any proof gate, verifier or merge step, the dispatcher SHALL read the PR's files with `gh pr view --json files` and sum `additions` and `deletions` over the files whose path matches no `pr_size_exclude` glob. A sum over `pr_max_lines` SHALL be a failure with reason `pr too large: <n> lines, split it`: in a repo whose feat-53 ship entry has `merge` `true` it SHALL be a fix-attempt trigger whose failure output tells the engineer to keep a self-contained part within the cap and list the rest under `## Remaining` in the PR body; elsewhere it SHALL conclude `blocked` with `needs-human`. For an issue in an epic, a `## Remaining` section in the fixed PR SHALL be a re-plan trigger for the lead. The dispatcher SHALL never merge a PR over the cap, and SHALL treat a `gh` failure reading the files as a hold, never a pass.

#### Scenario: Oversize PR
- **WHEN** an engineer PR changes 1,240 lines outside the excluded globs and `pr_max_lines` is 500
- **THEN** the PR is not merged and the failure `pr too large: 1240 lines, split it` goes to a fix attempt in a ship repo

#### Scenario: Excluded fixtures
- **WHEN** a PR changes 300 lines of code and 900 lines under `tests/fixtures/` and `pr_size_exclude` holds `tests/fixtures/*`
- **THEN** the PR counts 300 lines and passes the cap

#### Scenario: Remaining work re-planned
- **WHEN** the fix attempt for an epic issue cuts the PR and lists work under `## Remaining`
- **THEN** the lead re-plans the phase with that list as the trigger

### Requirement: Boundary design review
`team_config_load` SHALL accept `boundary_globs` (array of glob strings, default `bin/team-*`, `claude/hooks/**`, `claude/agents/**`, `install.sh`, `install.ps1`) and `review_seconds` (default 600). After a plan passes the chief check, each current-phase issue whose declared files match a `boundary_globs` entry SHALL get one reviewer pass in design mode, with `--tools ""`, bounded by `review_seconds`, whose input is the approved epic, the built issue body and the phase's change files, fenced as untrusted data, and no code. The dispatcher SHALL accept only a `structured_output` of exactly `verdict` (`PASS` or `FAIL`), `findings` and `summary`; anything else SHALL be `FAIL`. The issue SHALL NOT get `ready` until its design review is `PASS` for the current plan. A `FAIL` SHALL be a failed check round for the plan, with the findings sent to the lead. The design review SHALL run after any checklist finding for a missing threat model and SHALL NOT replace it.

#### Scenario: Boundary issue reviewed first
- **WHEN** a passed plan holds an issue declaring `claude/hooks/new-guard.sh`
- **THEN** a design-mode reviewer pass runs on its body and the change files, and the issue gets `ready` only after `PASS`

#### Scenario: Design fails
- **WHEN** the design review returns `FAIL` with a finding
- **THEN** the issue stays not `ready` and the lead gets a revision pass with the finding

#### Scenario: Non-boundary issue
- **WHEN** an issue declares only `src/ui/button.tsx`
- **THEN** no design review runs for it

### Requirement: Review before push
`claude/agents/eng.md` and every role card built from it SHALL tell the engineer to commit and write `result.json` as `{"status":"review","commit":"<sha>"}` before pushing, and to push and open the PR only in a run resumed after a passed review. On a `review` result the dispatcher SHALL start, in parallel and counted against `concurrency`, an independent reviewer pass on that commit's diff against the merge base (read from the worktree, or from the run's verified bundle once feat-56 provides one), fenced, with `--tools ""` and bounded by `review_seconds`, and the feat-48 gate checks on that commit. When both pass it SHALL record `prepush.commit` and resume the engineer to push and open the PR (or push and open it itself once feat-56 moves pushing to the host); a branch head other than `prepush.commit` at that point SHALL be refused with `head changed after review`. A review `FAIL` or a failing check SHALL resume the engineer with the findings in `failure.md` as fenced data and SHALL count as a fix attempt (feat-53's counter in a ship repo, the same counter capped at 3 elsewhere, then `needs-human`). The pre-push pass SHALL never apply or stand in for the review label; the final-head review after CI SHALL remain the merge gate.

#### Scenario: Review passes before CI
- **WHEN** an engineer writes a `review` result and both the reviewer pass and the gate checks pass
- **THEN** the engineer is resumed to push, and CI first runs on a commit that already passed review

#### Scenario: Review fails before push
- **WHEN** the pre-push reviewer returns `FAIL`
- **THEN** nothing is pushed, the engineer is resumed with the findings, and the attempt is counted

#### Scenario: Head moved after review
- **WHEN** the branch head at push time is not `prepush.commit`
- **THEN** the push is refused with `head changed after review`

#### Scenario: Merge gate unchanged
- **WHEN** a PR passed the pre-push review but has no review label from a review actor on its final head
- **THEN** the merge gate does not merge it

### Requirement: Planned epic status
`team-status` SHALL show a `planned epics` section with one line per epic record: repo and number, phase of total, state, the last check result and round, and runs and tokens used against the budget keys. `team-status --json` SHALL carry the epic records without the approved epic text, and SHALL keep the `chief_answered` and `chief_escalated` counts beside new `lead_answered` and `lead_escalated` counts.

#### Scenario: Epic line
- **WHEN** an epic is building phase 2 of 3 after a passed round-1 check with 12 runs used of 40
- **THEN** its line reads `phase 2/3 building check=pass r1 runs=12/40`

### Requirement: Lead files alert the owner
`dnw-apply` SHALL include `claude/agents/lead-engineer.md`, `claude/agents/chief-plan-check.md` and `claude/agents/security-eng.md` in the files whose change it reports to the owner, alongside the existing team guard files.

#### Scenario: Card change alerts
- **WHEN** a merged commit changes `claude/agents/chief-plan-check.md`
- **THEN** `dnw-apply` reports it in its guard-change DM
