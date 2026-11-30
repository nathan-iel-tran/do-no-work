## ADDED Requirements

### Requirement: Guard log isolation in tests
Test suites SHALL NOT write the real guard log. `tests/run-all.sh` SHALL export `CLAUDE_GUARD_LOG` to a temporary file for the whole run, and every `tests/*_test.sh` that executes a guard hook SHALL set its own temporary `CLAUDE_GUARD_LOG` or `HOME`, so a standalone run is safe as well. `tests/test_isolation_test.sh` SHALL fail when any such suite, run with `HOME` at an empty directory and `CLAUDE_GUARD_LOG` unset, creates `$HOME/.claude/guard-log.jsonl`.

#### Scenario: Suite run with a fresh HOME
- **WHEN** a hook-executing suite runs with `HOME` at an empty directory and `CLAUDE_GUARD_LOG` unset
- **THEN** no `.claude/guard-log.jsonl` exists under that `HOME` afterwards

#### Scenario: Full run
- **WHEN** `tests/run-all.sh` runs
- **THEN** the line count of the real guard log is unchanged
