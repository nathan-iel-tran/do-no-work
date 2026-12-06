# PLAN

## Current State
- Phase: claude-review phase 1 (policy in code, ledger, no model approval) in review; merge, then `review-pin-bump` the fleet
- Next: merge, `review-pin-bump` the fleet (expect T2 PRs to need a human merge), then tune ask rules from real guard-log data
- Blocked: feat-29 needs feat-29a (#60) merged first, then a rebase onto main

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
