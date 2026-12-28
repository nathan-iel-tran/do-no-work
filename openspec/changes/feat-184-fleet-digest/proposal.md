## Why
- feat-184: on 27 Dec 2026 the owner approved owner-merge PRs unread (do-no-work #233, team-watch #60, ori-bot #331 and #329) and 9 PRs stalled waiting on owner merges.
- The approval flow merges without the owner reading every diff, so the owner needs one message of what merged (each with its revert), what sits in a veto window, what waits on a yes, and one merged PR a week to read.

## What changes
- New `bin/fleet-digest` with `daily` and `spotcheck`, read-only, repo list as `bin/fleet`, stdout is the whole message.
- `daily` lists merged PRs since a time with `gh pr revert` lines, open PRs in a veto window with hours left, PRs waiting on a hold yes, PRs waiting on an intent card, and per-PR errors; it prints one line when all are empty.
- `spotcheck` picks one merged PR from the last N days at random, skipping PRs whose current intent card says veto or hold.
- It reads `land.sh check` output (last line, and the `veto: ready at` line) as defined by the approval flow contract (feat-183); it never merges, labels or comments.
- Catalogue rows in `docs/REFERENCE.md` and `docs/scripts.md`. `bin/*` is installed wholesale by both installers, so they do not change.
