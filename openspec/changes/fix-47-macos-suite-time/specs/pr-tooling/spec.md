## ADDED Requirements

### Requirement: Isolated suites run once
`tests/test_isolation_test.sh` SHALL run the hook suites it covers (the `tests/*_test.sh` files that name `/claude/hooks`, listed by `tests/isolation-suites.sh`) under an empty `HOME` with `CLAUDE_GUARD_LOG` unset, and check that each passes and leaves no guard log. When `tests/run-all.sh` selects `test_isolation_test.sh`, it SHALL NOT run those covered suites a second time: it SHALL report each as `covered` in the result table and run it only inside the isolation suite. When the selection excludes `test_isolation_test.sh` (for example `--only 'hooks*'`), the covered suites SHALL run directly.

#### Scenario: Covered suite is not run twice
- **WHEN** `tests/run-all.sh` runs with `test_isolation_test.sh` selected and a covered suite `hooks_test.sh`
- **THEN** the table lists `hooks_test.sh` as `covered` and its checks appear once, in the isolation suite's output

#### Scenario: Filtered run still runs the suite
- **WHEN** the user runs `tests/run-all.sh --only 'hooks*'`
- **THEN** `hooks_test.sh` runs directly and the table lists it as `pass` or `FAIL`
