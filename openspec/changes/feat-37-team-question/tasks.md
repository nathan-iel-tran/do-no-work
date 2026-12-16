## How to work this change
- Stacked on `feat-36-software-team` (PR 66, not merged). Base the branch on it; the spec delta modifies requirements that change adds.
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no `timeout`, `flock` or GNU-only flags. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with fake `gh` and `claude` on `PATH`; never the real home, never the network.
- Public repo: placeholders only (`o/app`, `alice`), nothing personal.

## 1. Dispatcher: asking and the cap
Files: `tests/team_dispatch_test.sh`, `bin/team-dispatch`.
- [x] 1.1 Extend the fake `gh`: a comments list per issue, `gh issue comment` appends to it and prints `<issue url>#issuecomment-<id>`, `gh api repos/<o>/<r>/issues/<n>/comments` returns it, failure switches for the comment post and the comments read; fake `claude` mode `question` writing `{"status":"question","question":...}` (text from the environment) and `HANDOFF.md`
- [x] 1.2 Tests, asking: question posted as `## team question` plus the text; one edit adds `question` and removes `claimed:eng`; label created once; record `question` with `questions` 1, `question`, `question_comment`; worktree kept; no `needs-human`; `ready` never re-added
- [x] 1.3 Tests, invalid results: no `HANDOFF.md`, missing, non-string, blank and oversized question all `failed` with `needs-human` and no `team question` comment; comment post failure and label edit failure `failed`; unreadable comment URL `failed`
- [x] 1.4 Tests, security: hostile question (metacharacters, `$(...)`, backticks, quotes, a fence line, a heading, control characters) posted verbatim minus control characters, planted command never runs, text in no `gh` or `claude` argument, none in the record's `reason`
- [x] 1.5 Tests, cap: second question allowed; third is `blocked` with `needs-human`, `claimed:eng` removed, one comment, no `team question`, no `question` label; fresh run after the cap resets `questions`
- [x] 1.6 Implement `finalize_question`, `post_question` and the record fields; `question` filter on the board and on `--once`

## 2. Dispatcher: resuming with the answer
Files: `tests/team_dispatch_test.sh`, `bin/team-dispatch`.
- [x] 2.1 Tests, resume: question record plus `ready` from an allowed actor resumes in the same worktree (not recreated), `runs` incremented, `questions` kept, prompt names `.claude/HANDOFF.md` and `.claude/team/answer.md`, comment text never in the prompt, new fence per run
- [x] 2.2 Tests, trust: answer from an author outside `label_actors` absent from `answer.md` and from argv and logged as ignored with its author but not its text; case-insensitive author match; comment before the question dropped; spoofed `team question` header does not move the boundary; `ready` from an outsider not dispatched; `ready` plus `question` not dispatched; no trusted comment gives a "no answer" file and still starts; fence line in an answer fails `fence collision`; comments API failure leaves `ready` and exits 1; paginated comments; `--dry-run` lists the resume and writes nothing
- [x] 2.3 Tests, stale files: `answer.md` removed before a handoff resume and before a fresh run
- [x] 2.4 Implement `gather_answers`, `write_answers`, resume modes (`new`, `handoff`, `answer`) and the prompt text
- [x] 2.5 Merge feat-36's approved-text resume: one kept-text mechanism (`runs/<key>.approved`) for both resumes. Tests: answer resume writes `issue.md` from the kept text, an edited title or body (or a missing kept text) blocks with `needs-human` and no engineer, a failed text read stays `question` and exits 1, `--dry-run` only logs, no `.issue.txt` file

## 3. Status
Files: `tests/team_status_test.sh`, `bin/team-status`.
- [x] 3.1 Tests: `question` ranks after `running` and before `handoff`; `questions=N` shown when above 0; question text shown; `questions  <open> open, <asked> asked` line only when something asked; `--json` carries the fields; neither `gh` nor `claude` called
- [x] 3.2 Implement the rank, detail and summary line

## 4. Chief hook and agents
Files: `tests/team_hooks_test.sh`, `tests/team_agents_test.sh`, `claude/hooks/team-chief-context.sh`, `claude/agents/eng.md`, `claude/agents/chief.md`.
- [x] 4.1 Tests, hook: `open questions` section lists `[question]` issues of allowed repos only, titles clipped and cleaned like the board, empty case says none, gh searched for `question`, failure gives `board unavailable` in both sections
- [x] 4.2 Tests, agents: `eng.md` has `"status":"question"`, `answer.md`, "genuinely blocked", one question, the cap; `chief.md` has `question`, `team answer`, `needs-human` and untrusted comments
- [x] 4.3 Implement the hook section and the two agent texts

## 5. Docs, release notes and checks
Files: `docs/team.md`, `docs/scripts.md`, `docs/hooks.md`, `changelog.d/feat-37.md`, `TODO.md`, `PLAN.md`, this `tasks.md`.
- [x] 5.1 `docs/team.md`: `question` label, the question loop in "Day to day", the answer trust rule in "Security model"; `docs/scripts.md` and `docs/hooks.md` cards
- [x] 5.2 `changelog.d/feat-37.md` (one line), `TODO.md` and `PLAN.md` current
- [x] 5.3 `./tests/run-all.sh`, shellcheck on the changed scripts, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, `openspec validate feat-37-team-question --strict`, `openspec validate --all --strict`
