# PLAN

## Current State
<<<<<<< HEAD
- Phase: software team (feat-36, feat-37, feat-39, feat-41) merged; feat-42 correction miner (weekly, drafts for `/correct`) and feat-45 (the chief answers engineer questions, `chief-answer`) in review
- Next: merge feat-42 and feat-45, archive feat-37, then feat-39, then feat-41, then feat-42, then feat-45, then the review-policy receipt rule after feat-40; `team-schedule install` on the host, topic the first repo `claude-team`, run `team-miner --dry-run` once and file the first `ready` issue
=======
- Phase: software team (feat-36, feat-37, feat-39, feat-41) merged; feat-42 correction miner (weekly, drafts for `/correct`) and feat-46 (chief knowledge lookup and scoped updates) in review
- Next: merge feat-42, archive feat-37, then feat-39, then feat-41, then the review-policy receipt rule after feat-40; `team-schedule install` on the host, run `team-miner --dry-run` once and file the first `ready` issue
>>>>>>> origin/feat-46-chief-knowledge
- Blocked: nothing

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
