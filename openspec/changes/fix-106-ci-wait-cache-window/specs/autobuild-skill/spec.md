## MODIFIED Requirements

### Requirement: ci-wait documents the foreground cap
`bin/ci-wait` SHALL state in its header that a foreground Bash call is capped at 10 minutes and that a subagent's prompt cache expires after 5 minutes, and name the `run_in_background` and `CI_WAIT_TIMEOUT=270` patterns.

#### Scenario: Reading the header
- **WHEN** a caller reads the ci-wait header
- **THEN** it names the 10-minute cap, the 5-minute cache window and both patterns
