## Context
The librarian timer is the model: a service and a calendar timer on systemd, a `StartCalendarInterval` plist on launchd, one crontab line, all rendered from heredocs in `bin/team-schedule` and checked by `tests/team_schedule_test.sh`. The miner is the same shape with one difference, a weekly rather than daily calendar.

## Decisions
- One list per scheduler holds every unit (`SYSTEMD_UNITS`, `SYSTEMD_TIMERS`, `LAUNCHD_LABELS`), so `install`, `remove`, `status` and `print` pick the miner up without new branches. `need_scripts` adds `team-miner`, so `install` refuses before writing anything when it is missing.
- The weekday is fixed at Sunday (`Sun` in `OnCalendar`, `Weekday` 0, cron day-of-week 0). The review that found the gap asked for "weekly", not a choice of day; a second key would add a check and a doc row for no stated need. The time is `miner_at`, default `03:30`, so it never overlaps the librarian at `02:30`.
- `Persistent=true` on the systemd timer: a laptop that is off on Sunday runs the miner at the next login, as the librarian does.
- `next` for the miner reads the installed schedule, never `config.json`, like `librarian`:
  - systemd: the `next` of `dnw-team-miner.timer` from `list-timers`.
  - launchd: `Hour`, `Minute` and `Weekday` from the installed plist; the next local time with that weekday.
  - cron: the uncommented `team-miner` line; `cron_line_epoch` now accepts a single day-of-week field (0 to 7, 7 is Sunday) with day-of-month and month `*`.
  Weekly arithmetic takes the next local `HH:MM` from `next_aligned`, adds the whole days to the target weekday once, and then snaps the result back onto local `HH:MM` (a shift of under 12 hours). Stepping fixed 86400 s days would skip a Sunday when a spring-forward falls on it for a time near midnight, or return a time a day late after a fall-back; the snap avoids both. The daily and interval arithmetic is unchanged.
- `cron` `install` only prints lines, but it runs the same script check as the other two, so a missing `team-miner` is refused there too.
- The command still fails only when no time at all is known. A host with only a miner timer now has a time, so that case succeeds.
- `team-status` reads `$TEAM_STATE_DIR/miner/<date>.json`, the record `team-miner` already writes, picks the newest by name and prints status, candidates, classes, filed, commented, dropped and withheld. Files that are not dated records (`ledger.json`, `candidates.ndjson`, `last-good.json`) are not matched.
- `dnw-doctor` calls the installed `team-schedule next` only when a team config exists, so a host without a team never sees the check. It warns for a missing librarian or miner timer and does not look at `dispatch`, which launchd cannot report. A failure to read the schedule is a warn with the first line of its reason, never a fail: the doctor must not fail an apply because a service manager is unreachable. The `scheduler <name> (auto)` notice that `team-schedule` writes to stderr under `scheduler: auto` is skipped, so the reason shown is the real one. The fix is `team-schedule install` only when the reason itself says to run it (no timer installed, or only the launchd dispatch agent loaded); for another failure (systemd older than 250, an invalid config) installing would not help, so the fix is `team-schedule next` to see the error.

## Risks
- A weekly job that has never run may fail on its first real run (the docs call the first run a manual step). That is why `install` is separate from the code: the owner can `team-schedule install` after one manual `team-miner` run, and `remove` takes the timer away again.
- `bin/team-lib.sh` is a guard file; the diff there is the config default and one check line.
