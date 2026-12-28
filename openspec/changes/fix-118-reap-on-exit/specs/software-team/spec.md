## ADDED Requirements

### Requirement: Finalise a run when it exits
When `team-dispatch` starts an engineer run it SHALL also start a detached watcher in the dispatcher's environment. When the run's exit file is written the watcher SHALL run one tick of the same script, retrying every 5 seconds up to 60 times while another tick holds the lock (exit 3). A tick that cannot run SHALL be logged in the run's log and SHALL leave the run for the timer. The watcher SHALL start only when the config key `reap_on_exit` is true (default false) and the dispatcher was not started with `--once`. A run that exits non-zero or without a pr result SHALL wait 60 seconds before the tick so a run that fails or hands off at once cannot claim and resume in a tight loop.

#### Scenario: Run exits between ticks
- **WHEN** an engineer run exits and writes its result
- **THEN** its record is finalised within seconds without another timer tick

#### Scenario: Another tick holds the lock
- **WHEN** the run exits while a tick holds the lock
- **THEN** the watcher retries and finalises the run once the lock is free

#### Scenario: Run killed before it writes an exit file
- **WHEN** the run's process is gone and no exit file exists
- **THEN** the watcher exits and the next timer tick reaps the run
