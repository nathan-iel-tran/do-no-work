## ADDED Requirements

### Requirement: Drive runtime check
`dnw-doctor` SHALL report the browser-driving runtime in the `tools` area without changing anything: `ok tools drive runtime <key>` when `deps/<key>/READY` exists for the key of the installed engine; `warn tools drive runtime missing` with the fix `dnw-drive setup` when no runtime was ever built; `warn tools drive runtime stale` with the same fix when runtimes exist but none for the current key. It SHALL compute the key exactly as `dnw-drive` does and SHALL NOT start a browser or call `npm`. These findings SHALL never be `fail`.

#### Scenario: Never set up
- **WHEN** the engine is installed and `${DNW_DRIVE_HOME}` holds no `deps/` entry
- **THEN** a `warn tools drive runtime missing` finding with the fix `dnw-drive setup` is printed and the exit code is unaffected

#### Scenario: Engine updated
- **WHEN** `deps/<old key>/READY` exists and the installed lockfile now gives another key
- **THEN** a `warn tools drive runtime stale` finding is printed

#### Scenario: Ready
- **WHEN** `deps/<key>/READY` exists for the installed engine
- **THEN** an `ok tools drive runtime <key>` finding is printed

### Requirement: Drive runtime refresh on apply
After installing and before running `dnw-doctor`, `dnw-apply` SHALL run `~/.local/bin/dnw-drive setup` when at least one `deps/*/READY` exists under the drive runtime directory and none exists for the newly installed engine's key, and SHALL print `drive runtime: rebuilt <key>` on success or `drive runtime: setup failed, run dnw-drive setup` on failure. A failed setup SHALL NOT change the apply's exit code, which stays the doctor's. When no runtime was ever built it SHALL NOT run setup. `dnw-apply --dry-run` SHALL add `would rebuild drive runtime: yes|no` to its plan and run nothing.

#### Scenario: Lockfile changed on main
- **WHEN** an apply installs a new `drive/package-lock.json` on a machine with a ready runtime for the old key
- **THEN** `dnw-drive setup` runs once and the output holds `drive runtime: rebuilt <new key>`

#### Scenario: Machine never opted in
- **WHEN** no `deps/*/READY` exists
- **THEN** `dnw-drive setup` is not run and no `drive runtime` line is printed

#### Scenario: Rebuild fails
- **WHEN** the rebuild's `npm ci` fails
- **THEN** `drive runtime: setup failed, run dnw-drive setup` is printed, the applied commit is still recorded, and the exit code is the doctor's

#### Scenario: Dry run
- **WHEN** `dnw-apply --dry-run` sees a lockfile change and a ready runtime for the old key
- **THEN** the plan says `would rebuild drive runtime: yes` and nothing is built
