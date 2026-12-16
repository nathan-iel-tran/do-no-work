# PLAN

## Current State
- Phase: software team (feat-36, feat-37, feat-39) merged; feat-42 correction miner (weekly, drafts for `/correct`) in review
- Next: merge feat-42, archive feat-37 then feat-39, then `team-schedule install` on the host, run `team-miner --dry-run` once and file the first `ready` issue
- Blocked: nothing

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
