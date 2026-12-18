## Why
Since feat-37 an engineer that is blocked on a decision parks its issue and waits for the owner. Most of those questions are small and the chief of staff already holds what answers them: the owner's `chief.md`, their memory index, the repo's own rules and the lessons the team has learned. The owner asked not to be the one answering. The dispatcher should hand each question to the chief first and only bring the owner the ones the chief cannot or must not settle.

## What Changes
- **Chief answer pass** (`bin/team-dispatch`): on an engineer `question` result, before anything is posted, run one bounded headless pass `claude -p --agent chief-answer` with no tools. Everything it may use arrives on standard input: the owner's private `chief.md` as trusted instructions, then the question, the approved issue text, the engineer's `HANDOFF.md`, the target repo's `CLAUDE.md`, the lessons for that repo and the owner's memory index, each between per-pass fence lines as untrusted data. It replies with one JSON object `{"decision":"answer"|"escalate","answer":"...","reason":"..."}`.
- **Fail closed**: the script validates that object. Anything invalid, empty, over size, an error exit or a timeout is an escalation. A question that touches an owner-only topic (credentials, production deploys, deleting data, guard hooks, review workflows, money) is escalated without running the model.
- **Answer path**: the dispatcher posts `## team answer (chief)` and the answer as an issue comment, records the posted comment's id and the answer in the run record (`status` `answered`), keeps `claimed:eng` and resumes the engineer in the same worktree with the answer as fenced untrusted data in `.claude/team/answer.md`, the way an owner answer is used today. Only the dispatcher's own record makes a comment a chief answer; no comment is ever recognised by its header or author.
- **Escalate path**: today's flow (`## team question` comment, `question` label, owner answers and relabels `ready`) with one added line carrying the chief's reason.
- **Rounds**: chief answers and owner answers share the existing cap of 2 per issue.
- **Config**: `chief_answers` (default `true`) switches the pass off; `chief_answer_seconds` (default 300) is its own wall-clock cap, separate from `max_run_minutes`.
- **Status**: `team-status` shows per run how many questions the chief answered and how many it escalated, and a line with both counts for the last 7 days.
- **Agents**: new `claude/agents/chief-answer.md`; `chief.md` learns that a `team question` that ends with an escalation line is the owner's to answer.
- Docs, tests (`tests/team_chief_answer_test.sh` plus extensions of the status, agents and lib suites), `changelog.d/feat-45.md`.

## Non-goals
- No change to who may apply `ready`, the actor check, the approval-bound issue text, the deny list or any guard hook.
- The chief pass never labels, merges, edits an issue or reads GitHub on its own: it has no tools and the dispatcher acts on its validated JSON only.
- No learning loop: it does not write lessons or memory, and it does not re-answer a question the owner already escalated.
- Not the interactive `chief`: that agent still answers `question` issues in a session when the owner asks.
- No per-repo or per-topic switch, and no new GitHub label.

## Impact
- Guard files: `bin/team-dispatch` and `bin/team-lib.sh` are in the `dnw-apply` alert list, so the owner is told once. No guard hook (`autonomy-gate`, `autonomy-toggle`, `gate-self-merge`, `openspec-autonomy`) and no deny rule changes. `claude/agents/chief-answer.md` is a new agent file and is not in the alert list (see Open items in the design).
- What an unattended agent can do afterwards that it could not before: a model run by the dispatcher can decide, with the owner's private notes in its context, that an engineer's question is answered and have the answer posted as an issue comment and given to the engineer. That is the new authority. It is bounded by: no tools, a JSON-only contract the script validates, an owner-only topic list the script enforces before the model runs, the 2-round cap, the existing fenced-data handling of the answer, and `chief_answers: false`. The comment text is public on a public repo, so the agent is told never to repeat private notes.
- Already-installed machines: `dnw-apply` installs the changed scripts and the new agent file; nothing else is needed. The pass uses the same `claude` and `gh` logins the dispatcher already needs. A config without the new keys behaves as `chief_answers: true`; a host whose `chief.md` is missing escalates every question, which is the old behaviour.
- Installers: `claude/agents/*.md` is in the managed set through `scripts/install-manifest.sh`, so `install.sh` and `install.ps1` (which runs `install.sh --copy`) place `chief-answer.md` with no installer edit; the install suite covers both modes.
- Files: `bin/team-dispatch`, `bin/team-lib.sh`, `bin/team-status`, `claude/agents/chief-answer.md`, `claude/agents/chief.md`, `examples/team/config.json`, `tests/team_chief_answer_test.sh`, `tests/team_status_test.sh`, `tests/team_agents_test.sh`, `tests/team_lib_test.sh`, docs, `changelog.d/feat-45.md`.
