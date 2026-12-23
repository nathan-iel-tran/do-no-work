## Why
team-watch, a separate read-only live view of the software team, needs two facts only do-no-work can state: which repos the dispatcher would act on, and when the scheduler fires next. Today the first needs the whole `team-status` text and the second needs a human reading `team-schedule status`. Neither has a machine-readable form, so team-watch would either guess or re-implement the scope rules.

## What Changes
- `team-status --scope-json` prints the topic scope as one JSON object: topic, owners, repos, and whether any owner's search was cut off at the search limit. One `gh search repos` per owner, the same call dispatch makes; no per-issue call, no write.
- `team-schedule next` prints the next dispatcher tick and the next librarian run as ISO-8601 UTC times in one JSON object, computed from the installed timer. No installed timer is an error, never a guessed time.
- Both commands exit non-zero with the reason on stderr and print nothing on stdout when they fail.
- `docs/team.md` "Day to day" points at team-watch for the live picture.

## Impact
- Affected spec: `software-team`.
- Affected code: `bin/team-status`, `bin/team-schedule`, `bin/team-lib.sh` (records which owners hit the search limit), `docs/scripts.md`, `docs/team.md`, `README.md`.
- No label, state or config write. No new installed file, so no installer change.
