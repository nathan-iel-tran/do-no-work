## Why
The nightly librarian loses lessons (24 Dec 2026 factory gaps G7 and G8; the security review of the librarian input):
- It searches `--merged-at <local yesterday>`, but GitHub buckets merge dates by UTC day and the run is at 02:30 AEDT (15:30Z), so a PR merged between 02:30 and 11:00 AEDT is never collected. team-watch #17, merged 23:56Z on 23 Dec, is already lost.
- A failed or missed night is never made up: five nights, 17 to 21 Dec, were lost.
- The agent run has no timeout, so a hung model run holds the systemd unit open and the timer never fires again.
- Lessons are taken from any PR author and from a body edited after the merge.

## What Changes
- `bin/team-librarian` collects PRs merged in an exact UTC window, from an hour before a watermark to the start of the run, instead of a date (the hour covers a PR GitHub's eventually consistent search had not indexed when the last run looked). The watermark is `$TEAM_STATE_DIR/librarian/watermark`, advances only when the window's lessons are pushed or there was nothing to push, and a failed night leaves it. The window is capped at 14 days and a capped window is reported. `--date` stays as an explicit one-day (UTC) window that never touches the watermark.
- A PR is collected only when its author is a login in `label_actors` (the owner and the bots run on purpose, which share one `gh` login).
- A failed, timed-out or result-less agent run puts `lessons/` back to its committed state (`git checkout -- lessons`, `git clean -fdq -- lessons`; the repo was verified clean at the start), so the next night is not blocked by `config repo dirty`.
- The agent run is bounded by the new `librarian_timeout_seconds` (default 1800), through a shared `team_bounded` in `bin/team-lib.sh` that `team-security` and `team-mechanic` now delegate to. `team_now` (`TEAM_NOW` override for tests) sits beside `team_today`.
- The PR search page rises from 100 to 1000 (the GitHub maximum) because a window can now span days.
- Night records hold `from` and `to` instead of `date`.
- Docs: `docs/scripts.md`, `docs/team.md`, `docs/config.md`, `examples/team/config.json`.
- Tests: `tests/team_librarian_test.sh` (fake `gh` filters by merge time), `tests/team_lib_test.sh`.

## Non-goals
- No change to the lesson file format, the agent card, the stale pass, the commit message, the timer or `team-schedule`.
- The PR body is read as it is at collection time, not as it was at merge: GitHub keeps no cheap record of the merge-time body (edit history needs one GraphQL call per PR and write access). The author allowlist is the mitigation; the residual limitation is recorded in design.md.
- No reset after a run the checks refuse (an edit outside `lessons/`, a deleted or blanked lesson): that tree is kept for the owner to read, as before.

## Impact
Modified spec `software-team`: Nightly librarian. Touches `bin/team-lib.sh`, which is on the `dnw-apply` alert list, but no guard hook and no deny rule; no agent can do anything new (the librarian's tools and settings are unchanged, and it now collects from fewer PRs). The script itself gains `git checkout` and `git clean` limited to `lessons/`, in a repo it checked was clean before the agent ran, and only after the agent run failed. An installed machine needs only `dnw-apply`: the timer units are unchanged, `librarian_timeout_seconds` is optional, and the first run after the change has no watermark, so it collects the last 14 days once (the agent files each lesson once, so repeats merge into existing files).
