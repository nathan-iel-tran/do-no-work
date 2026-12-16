# PLAN

## Current State
- Phase: feat-36 software team (chief, engineers, librarian, scheduler) integrated and in review; feat-37 (engineer `question` status) stacked on it
- Next: merge feat-36, then feat-37, then `team-schedule install` on the host and file the first `ready` issue
- Blocked: nothing

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
