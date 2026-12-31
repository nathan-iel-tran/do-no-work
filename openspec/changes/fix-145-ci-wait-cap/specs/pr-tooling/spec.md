## ADDED Requirements

### Requirement: Foreground wait cap
`ci-wait` SHALL lower any `CI_WAIT_TIMEOUT` above 270 seconds, the default of 1200 included, to 270 unless `CI_WAIT_BACKGROUND=1` is set, and when it lowers it SHALL print `ci-wait: capped CI_WAIT_TIMEOUT at 270s for a foreground call; run it with run_in_background and CI_WAIT_BACKGROUND=1 to wait longer` to stderr. With `CI_WAIT_BACKGROUND=1` it SHALL keep the requested timeout. `CI_WAIT_BACKGROUND` unset or `0` SHALL mean foreground; any other value SHALL exit 2 naming the variable. A capped run that still has pending checks SHALL print the current results and `timed out after 270s` and exit 1, never 0. The cap SHALL change no other exit code or output.

#### Scenario: Default is capped
- **WHEN** `CI_WAIT_TIMEOUT` is unset and a check stays in progress
- **THEN** stderr carries the cap line and `timed out after 270s`, and the exit code is 1

#### Scenario: Large value is capped
- **WHEN** `CI_WAIT_TIMEOUT` is 900 and `CI_WAIT_BACKGROUND` is unset
- **THEN** the wait ends at 270 s with exit code 1

#### Scenario: Background keeps the long wait
- **WHEN** `CI_WAIT_BACKGROUND=1` and `CI_WAIT_TIMEOUT=900`
- **THEN** no cap line is printed and the wait runs to 900 s

#### Scenario: Timeout at or below the cap
- **WHEN** `CI_WAIT_TIMEOUT` is 270 or less
- **THEN** no cap line is printed and the timeout is unchanged

#### Scenario: Capped run is never a pass
- **WHEN** a capped run reaches 270 s with a check still pending
- **THEN** the exit code is 1

#### Scenario: Invalid background value
- **WHEN** `CI_WAIT_BACKGROUND=yes`
- **THEN** it exits 2 naming `CI_WAIT_BACKGROUND` and polls nothing
