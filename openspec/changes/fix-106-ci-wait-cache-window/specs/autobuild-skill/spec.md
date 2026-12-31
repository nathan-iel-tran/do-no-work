## MODIFIED Requirements

### Requirement: ci-wait documents the foreground cap
`bin/ci-wait` SHALL state in its header that a foreground call never waits past 270 seconds so that a subagent's prompt cache, which expires after 5 minutes, survives, and name the `CI_WAIT_TIMEOUT=270` foreground pattern and the `run_in_background` with `CI_WAIT_BACKGROUND=1` pattern.

#### Scenario: Reading the header
- **WHEN** a caller reads the ci-wait header
- **THEN** it names the 270-second foreground cap, the 5-minute cache window and both patterns
