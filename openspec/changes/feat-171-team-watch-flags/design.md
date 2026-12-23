## Context
team-watch polls both commands every 60 s with a 10 to 30 s timeout and shows `?` plus the stderr reason on failure. The JSON shapes are its contract.

## Decisions
- `--scope-json` reuses `team_scope_init` and `team_scope_repos`, so it lists exactly what `team_repo_allowed` accepts: allow and deny rules applied, archived repos dropped, sorted case-insensitively.
- Truncation: the library already treats a search that returns the 1000-result limit as a failure for that owner and drops its repos from the scope. It now also records those owners in `truncated.txt` beside `failed.txt`. `--scope-json` reports them (`truncated`, `truncated_owners`) and exits 0 with the repos of the other owners, because the dispatcher's own view is the same partial list. Any other owner failure (gh error, timeout, malformed JSON) prints nothing on stdout, names the owner on stderr and exits 1.
- `--scope-json` stands alone: it cannot be combined with `--json`, `--all` or `--coverage`, and does not need the state directory.
- `next` per scheduler:
  - systemd: `systemctl --user list-timers --all --output=json 'dnw-team-*'` (systemd 250+); `next` is epoch microseconds and covers the monotonic dispatch timer too.
  - launchd: a loaded agent is required. The librarian time is the next `Hour`:`Minute` read from the installed plist, in local time. launchd does not expose when a `StartInterval` job fires next, so `dispatch` is null with a reason.
  - cron: `crontab -l` must contain the team-dispatch or team-librarian line; times come from the installed line's fields (the next aligned minute or hour, or the next daily time), in local time, never from `config.json`.
- A time that cannot be known is null with a reason in `unknown`; the command fails only when no time at all is known. The miner has no timer in `team-schedule`, so `miner` is always null.
- Local-time arithmetic ignores a DST change inside the interval; it can be an hour off on the day of a change.
