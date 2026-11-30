## ADDED Requirements

### Requirement: Guard log isolation in tests
Test suites SHALL NOT write the real guard log. `tests/run-all.sh` SHALL export `CLAUDE_GUARD_LOG` to a temporary file for the whole run, and every `tests/*_test.sh` that executes a guard hook SHALL set its own temporary `CLAUDE_GUARD_LOG` or `HOME`, so a standalone run is safe as well. `tests/test_isolation_test.sh` SHALL discover every suite that references `claude/hooks`, run each with `HOME` at an empty directory and `CLAUDE_GUARD_LOG` unset, and fail when a suite exits non-zero or creates `$HOME/.claude/guard-log.jsonl`.

#### Scenario: Suite run with a fresh HOME
- **WHEN** a hook-executing suite runs with `HOME` at an empty directory and `CLAUDE_GUARD_LOG` unset
- **THEN** no `.claude/guard-log.jsonl` exists under that `HOME` afterwards

#### Scenario: New hook suite forgets isolation
- **WHEN** a new `tests/*_test.sh` that references `claude/hooks` runs a guard hook without setting `CLAUDE_GUARD_LOG` or `HOME`
- **THEN** `tests/test_isolation_test.sh` discovers it and fails

#### Scenario: Suite aborts early
- **WHEN** a discovered suite exits non-zero under the fresh `HOME`
- **THEN** `tests/test_isolation_test.sh` fails instead of passing vacuously
