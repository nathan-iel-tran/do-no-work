## Window, not a date
GitHub search buckets `merged:<date>` by UTC day. A run at 15:30Z that asks for the previous local day gets the UTC day that is still only half over, and the next night asks for the next day, so the second half of that UTC day is in no window. The search takes an exact range, `merged:<from>..<to>` with `YYYY-MM-DDTHH:MM:SSZ` bounds (checked against the live API, both bounds inclusive), so the window is `[watermark, start of this run]`.

`to` is the start of the run, not the time of the search, so a PR merged while the run is working falls in the next window. Bounds are inclusive, so a PR merged in the very second of a boundary can be collected twice; the agent files each lesson once.

## Overlap
GitHub search is eventually consistent: a PR merged seconds before a run may not be indexed when that run looks, and a window that starts exactly at the watermark would then exclude it the next night. The window therefore starts `OVERLAP_SECONDS` (one hour) before the watermark, never earlier than the 14 day floor. A PR merged in the last hour before a run is collected by that night and the next; the librarian card already merges a lesson whose PR is in an existing file's `sources` into that file, so the repeat is filed once. One hour is a margin, not a measured lag. The watermark file still holds the run's start, so the overlap does not compound.

## Watermark
`$TEAM_STATE_DIR/librarian/watermark` holds one UTC timestamp, written through a temporary file and `mv`. It is state, not config: it lives beside the night records and is not in the private config repo. `team-status` and team-watch read `librarian/*.json` only, so the file does not show as a night.

It advances to `to` when the window's lessons are recorded: after the push, or when there was nothing to commit (no PR with lessons and no stale flag, or an agent run that changed nothing). It does not wait for `reindex_command` or the daily log, which fail for reasons that have nothing to do with the lessons; waiting would re-collect a window already pushed. Every earlier failure (config, `gh`, topic scope, agent, timeout, the checks on the agent's changes, the pull, the push) leaves it, and the next run's window starts where the last good one ended. A commit kept local after a push failure is pushed by the next run that makes a commit, through its `pull --rebase` and push; a run with nothing to commit advances the watermark and does not push it.

An unreadable or non-timestamp watermark, or one after the run's start, fails the night with the path and the fix (remove it to restart from the cap) rather than guessing.

## Cap
The window never starts more than 14 days before the run (`MAX_WINDOW_DAYS`, a constant: the cost is one agent run over at most 14 days of lessons). With no watermark the window is the cap, which also recovers what the old date bug and the outage dropped; the agent merges repeats into existing files. A watermark older than the cap is reported on stderr, in the night log, and in the daily log line and the record, naming the start of the collected window.

## Explicit day
`--date D` is `D T00:00:00Z..D T23:59:59Z`, the same bucket the old search used, for re-running a night by hand. It reads and writes no watermark: a manual re-run must not move the schedule.

## Page size
`gh search prs --limit` tops out at 1000. The first run and any backfill span days, so 100 per owner would drop lessons silently, the failure this change exists to remove. At the limit the script still warns.

## Authors
`label_actors` is the existing list of logins the team trusts (the owner and any bot run on purpose; the dispatcher says the bot and the owner share one `gh` login). A PR whose `author.login` is not in it (case-insensitive) is skipped, with a log line naming the PR and the login so a bot on another login is easy to spot. `owners` is not used: it names repo owners, and an author is not the owner of the repo.

The check runs after the `## Lessons` section is found, so the log names only PRs that had lessons to lose.

## Body at merge
Not available cheaply. A PR's edit history is GraphQL `userContentEdits` (one call per PR, and the viewer needs write access), and `gh search prs` returns no merge-time field for the body. The collected body is the body at collection time. With the author check, an edit after the merge needs a login that can edit the owner's or the bots' PRs, that is write access to the repo, so the remaining exposure is a collaborator rewriting an allowed author's PR body in the hours between merge and the next run. Recorded as a limitation, not closed.

## Failed agent run
`check_config_repo` requires a clean tree (untracked files included) before anything runs, so at the agent run `lessons/` equals HEAD. When the agent run exits non-zero, times out, or leaves no valid result file, the script runs `git checkout -- lessons` (only when `lessons/` has tracked files) and `git clean -fdq -- lessons`, so a mid-write kill does not leave the next night failing `config repo dirty` and the 14 day cap closing on the gap. Both name `lessons/` only (`tests/team_librarian_test.sh` fails when any `checkout` or `clean` call in the script does not), and the script still never runs `git rm`, `reset` or `restore`. If the reset itself fails, the failure message says so and the tree is left for the owner.

The reset does not follow the checks on a completed run (an edit outside `lessons/`, a deleted or blanked lesson): there the tree is the evidence of what the agent did, and the night reports it as before.

## Agent timeout
`librarian_timeout_seconds` (1 to 86400, default 1800) bounds the agent run with `team_bounded`: `timeout -k 5`, else `gtimeout`, else a built-in watcher, the same helper `team-security` and `team-mechanic` had as private copies and now call. The default is above the 900 s of the security model pass because a first run or a backfill hands the agent up to 14 days of lessons. A timeout fails the night as any agent failure does (exit 1, notified, watermark kept).

## Prompt date
The agent writes `created` and `last_verified` from the date in its prompt. With a window there is no single merge day, so the prompt carries the run's local date and names the window.

## Archive order
`feat-61-learn-from-engine` also modifies Nightly librarian (learn scope). This delta repeats its wording, so archive this change after it.
