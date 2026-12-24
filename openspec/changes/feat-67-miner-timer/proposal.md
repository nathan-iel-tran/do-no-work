## Why
`team-miner` has never run: `team-schedule` installs a dispatcher and a librarian timer and no miner timer, so the weekly job the docs describe never fires. A dry run on 24 Dec 2026 found 153 candidate corrections for the last 7 days (35 from transcripts, 100 from GitHub, 18 mined), 13 of 80 merged PRs fixed again within 14 days, and bash 3.2 / BSD portability blocked four PRs inside five days (about 4 rounds of 25 to 60 minutes). Nobody grouped those repeats, so each cost a round again. `docs/scripts.md` already says `team-schedule` writes three plists and three cron lines and `~/CLAUDE.md` says the weekly team-miner does the tally; the code does not (feat-42 moved the timer to a stacked change that never landed). Fixing that is the whole change.

## What Changes
- `bin/team-schedule` gains a miner timer next to the librarian's, on every scheduler it already supports: systemd `dnw-team-miner.service` and `.timer` (`OnCalendar=Sun *-*-* HH:MM:00`, `Persistent=true`), launchd `dev.do-no-work.team-miner` (`StartCalendarInterval` with `Weekday` 0), cron `M H * * 0`. `install`, `remove`, `status`, `print` and the script check cover it. `install` is idempotent, so a host that already has the other two timers gets only the new one.
- New config key `miner_at` (local `HH:MM`, default `03:30`, an hour after the librarian). The weekday is fixed at Sunday.
- `team-schedule next` fills `miner` with the next run read from the installed schedule, by the same rules as `librarian`, and gives a reason under `unknown.miner` only when it is null. Cron weekday fields are read.
- `team-status` prints the last miner run (`miner  <date>  <status>  ...`) beside the librarian's night, or `miner  none yet`.
- `dnw-doctor` warns when a team config exists and `team-schedule next` shows no librarian or miner timer, with `team-schedule install` as the fix. `dnw-apply` already runs the doctor, so its summary line carries the warning.
- Docs: `docs/scripts.md`, `docs/team.md`, `docs/config.md`, `examples/team/config.json`.

## Non-goals
- No change to `team-miner` itself, its agent card or `miner.json`. It is not run for real here.
- `dnw-apply` does not run `team-schedule install`. Today no timer is installed by `dnw-apply`; installing user units from an apply step is a separate decision for the owner.
- No security timer, no `team-dispatch --gc` timer, no per-weekday setting.
- No change to how the daily librarian and interval dispatch times are computed in `next`; those keep their existing limit (a time can read an hour off on the day of a daylight-saving change). Only the new weekly arithmetic is corrected for it.

## Impact
- Modified spec `software-team`: Config-driven scheduler, Next scheduled run. Added there: Last miner run in status. Modified `install-sync`: Doctor report (the `team` area); added there: Team timer check.
- Archive order: `feat-171-team-watch-flags` first. Its delta adds "Next scheduled run", which this change modifies; archiving this change before it fails with the requirement not found.
- Guard files: `bin/team-lib.sh` is on the `dnw-apply` alert list and gains one config key and its check, so `dnw-apply` DMs the owner once. No hook and no deny rule changes. An agent can do nothing it could not before: the new timer runs the existing `team-miner` with the same read-only learn scope, which files only draft `correction` issues and never labels `ready`.
- Already-installed machines: `dnw-apply`, then `team-schedule install` once (idempotent) to add the miner timer. Until then `dnw-doctor` warns.
