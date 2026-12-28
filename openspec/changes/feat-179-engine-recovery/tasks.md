## 1. Library and ledger
Files: `tests/team_recovery_ledger_test.sh`, `bin/team-recovery-lib.sh`, `bin/team-lib.sh`, `bin/team-dispatch`, `bin/dnw-apply`.
- [x] 1.1 Tests: attempt records carry engine_sha, cost, turns and duration; a launch failure takes no stale cost; one ledger line per attempt; the budget stops new claims and not resumes; config key validation
- [x] 1.2 `bin/team-recovery-lib.sh`, the `daily_budget_usd` config key, call sites in `begin_record`, `conclude`, `finalize_run`, `schedule`; installer and alert list

## 2. Requeue
Files: `tests/team_recovery_requeue_test.sh`, `bin/team-recovery-lib.sh`, `bin/team-dispatch`.
- [x] 2.1 Tests: requeue on a new sha, same sha, twice per issue, blocked never, engineer comment, dispatcher comment, closed issue, no sha
- [x] 2.2 `recovery_requeue_pass` and its call in `main`

## 3. Lessons in the prompt
Files: `tests/team_recovery_lessons_test.sh`, `bin/team-dispatch`, `bin/team-recovery-lib.sh`.
- [x] 3.1 Tests: fenced `lessons.md`, cap, other repos excluded, fence collision, prompt names the file and says untrusted
- [x] 3.2 `chief_src_lessons` directory argument, `recovery_write_lessons`, prompt text

## 4. Done result
Files: `tests/team_recovery_done_test.sh`, `bin/team-recovery-lib.sh`, `bin/team-dispatch`, `claude/agents/eng.md`.
- [x] 4.1 Tests: merged PR closes with a comment; open, other repo, older than the issue, missing pr, unreadable PR each fail
- [x] 4.2 `finalize_done`, the `done` case, the eng card schema

## 5. Status, config, docs
Files: `bin/team-status`, `examples/team/config.json`, `docs/team.md`, `docs/config.md`, `docs/scripts.md`, `changelog.d/feat-179.md`, `tests/suite-seconds*.txt`.
- [x] 5.1 `team-status` dollars per day, example config, docs, fragment, suite seconds
- [x] 5.2 `openspec validate feat-179-engine-recovery --strict`, targeted suites
