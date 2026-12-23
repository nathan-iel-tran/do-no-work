# PLAN

## Current State
- Phase: software team and merge guardrails hardening (head-bound independent review, review coverage, merge queue).
- Next: land the merge queue (feat-60) and the owner ruleset change; archive the merged feat-42, feat-46 and feat-52 changes in the next release; then feat-39, feat-41, the review-policy receipt rule; install gitleaks, osv-scanner and semgrep on the host and run `team-security --dry-run`; `team-schedule install`, `team-miner --dry-run`, first `ready` issue.
- Blocked: nothing

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
