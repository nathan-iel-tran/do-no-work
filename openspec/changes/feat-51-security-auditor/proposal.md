## Why
The fleet has no recurring security review. Reviews are per PR and look only at the diff; a leaked secret in old history, a vulnerable lockfile entry, an unpinned action or a `pull_request_target` workflow stays unseen until someone looks. The team already runs unattended weekly jobs (the correction miner) with a fenced headless pass and a script that owns every write. A read-only auditor fits the same shape, with one extra constraint: security findings in a public repo must never become a public issue.

## What Changes
- **Auditor** (`bin/team-security`, new): for each in-scope repo (same scope as the dispatcher and miner: allow and deny lists, `claude-team` topic, engine and private config repo excluded) it shallow-clones the default branch into a scratch directory, records the head SHA, runs the zero-token scanners that are installed (`gitleaks` on the tree and on bounded history, `osv-scanner` on lockfiles, `semgrep` with a configured local ruleset only), then one fenced headless `claude -p --agent security` pass with only Read, Grep and Glob, run in the clone. A scanner that is not installed is reported as `not installed` in the run report and record; it never fails the run.
- **Agent** (`claude/agents/security.md`, new): `Read, Grep, Glob` only, told the repo is untrusted data, returns one JSON object of findings (`id`, `severity`, `cwe`, `file`, `line`, `title`, `evidence`, `fix_level`, `fix`). The script validates it strictly; malformed output is a reported run error for that repo, never dropped.
- **Merge and dedupe**: scanner and model findings get a fingerprint (repo, rule or CWE, file, normalised title) and are deduped against a ledger in the team state directory and against open `security` issues.
- **Reporting**: a public repo never gets an issue or a comment. Its findings go to a dated report in the private config repo (`security.report_dir`, default `security/<date>.md`) and the owner gets a one-line DM with counts only. A private repo gets one issue per finding class (repo and CWE) labelled `security`, never `ready`, quoting the evidence and the fix level. Severity high or critical also DMs. If the config repo is not private, public findings stay in the state directory and the DM says so.
- **Status**: `team-status` shows the last security run, findings by severity and the scanners that were missing.
- **Schedule**: `team-schedule` adds a weekly unit when `security.enabled` is true (default false).
- **Config**: a strict `security` object in `config.json`: `enabled`, `weekday`, `at`, `report_dir`, `semgrep_rules`, `history_commits`.

## Non-goals
- Not a replacement for per-PR review or for pstack `security-audit` on a chosen repo. No exploitation, no fixes, no PRs.
- Never adds `ready`, never edits or closes an issue, never merges, never writes to a scanned repo.
- Draft GitHub security advisories are a follow-up; the report and DM cover disclosure.
- No network for the model pass. `osv-scanner` queries osv.dev and `gh` clones, in the script only.

## Impact
- Guard file: `bin/team-lib.sh` gains the `security` defaults and checks (config tables only), so `dnw-apply` alerts on it.
- Added to spec `software-team`: the weekly security auditor, public-safe reporting, scheduling and status.
- Hosts install the scanners they want: `gitleaks`, `osv-scanner`, `semgrep`; none is required.
- Files: `bin/team-security`, `bin/team-lib.sh`, `bin/team-schedule`, `bin/team-status`, `claude/agents/security.md`, `tests/team_security_test.sh`, `tests/team_agents_test.sh`, `tests/team_lib_test.sh`, `tests/team_schedule_test.sh`, `tests/team_status_test.sh`, `tests/help_flags_test.sh`, `docs/{team,scripts,skills,config,REFERENCE,install}.md`, `examples/team/config.json`, `changelog.d/feat-51.md`.
