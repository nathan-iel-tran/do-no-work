# PLAN

## Current State
- Phase: feat-171 (`team-status --scope-json`, `team-schedule next` for team-watch) in review; software team (feat-36, feat-37, feat-39, feat-41, feat-45, feat-49) merged; feat-42 correction miner, feat-46 (chief knowledge), feat-48 (repo-declared checks, allowlist, sandboxes; proof gate stacked) and feat-52 mechanic (`team-mechanic build` drafts new engineer roles checked by feat-50's role validator, `repair` fixes failing bots; always a PR only the owner merges) in review; feat-50 (engineer roles, designer) and feat-51 (read-only security auditor) merged; feat-57 (`pr-size` CI check, engineers check their branch size before opening a PR) merged; fix-54 (macOS CI leg on the owner's Mac Mini runner, fork PRs stay hosted) in review; feat-61 (librarian and miner learn from the engine repo) in review; docs-9 (autobuild reviews before push, reports once) in review; fix-55 (T2-only review holds exit 0, second-check batch artifacts unpack the same for one or many) in review
- Next: merge feat-46, feat-42 and feat-52, archive feat-37, then feat-39, then feat-41, then the review-policy receipt rule after feat-40; install gitleaks, osv-scanner and semgrep on the host, run `team-security --dry-run` once; `team-schedule install` on the host, run `team-miner --dry-run` once and file the first `ready` issue
- Blocked: nothing

## Outcome
The owner runs a fleet of about 20 repos hands-off: agents ship reviewed, green PRs with no manual toil, and the guardrails stop only what they should.

## Signals
- `dnw-guard-stats` over `~/.claude/guard-log.jsonl`: ask and deny counts per rule from real sessions. A frequent ask on a harmless command is toil.
- `fleet prs` / `fleet ready` over `~/.config/do-no-work/fleet.txt`: PRs stuck on red checks or missing `REVIEWED`.
- `dnw-doctor`: the live install matches main.
- Fleet chores done by hand in a session: each repeat is a missing command.
