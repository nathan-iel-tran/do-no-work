# PLAN

## Current State
- Phase: software team (feat-36, feat-37, feat-39, feat-41) merged; feat-42 correction miner, feat-45 (chief answers), feat-46 (chief knowledge) and feat-51 (weekly read-only security auditor, public-safe reporting) in review
- Next: merge feat-42, feat-45, feat-46, feat-51; set `security.enabled` and `team-schedule install` on the host after installing gitleaks, osv-scanner and semgrep; run `team-security --dry-run` once
- Blocked: nothing

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
