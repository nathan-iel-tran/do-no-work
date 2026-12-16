## Why
The rule "a correction that happens twice becomes a check that fails on the real past instance" depends on the owner noticing the repeat. The evidence is already on disk and in GitHub: transcripts where he redirected an agent, his PR review comments, `claude-review` blocking findings, reverted and quickly fixed PRs, and the reasons runs end `blocked`. Nothing reads it. The team needs a zero-judgment collector plus one model pass that groups it into classes and files each repeated class as a draft issue shaped for pstack `/correct`. The same data gives `team-status` the revert and fixed-within-14-days rates that show whether the environment is improving.

## What Changes
- **Miner** (`bin/team-miner`, new): collects candidate corrections over a window (default 7 days) with deterministic code: transcript turns that correct the agent and rejected tool calls; the owner's PR review comments and `claude-review` blocking findings; reverted and quickly fixed PRs via `review-eval mine`; blocked and failed run reasons. All collected text is untrusted and reaches the model only on stdin between per-run random fence lines.
- **Clustering** (`claude/agents/miner.md`, new, `sonnet`, no tools): one headless pass groups candidates into classes and answers with JSON only. The script validates it; invalid output fails the run and files nothing. The script, not the model, writes the quotes.
- **Filing**: a class with at least 2 distinct source events becomes one draft issue (`correction` + `draft`, never `ready`) in the relevant allowed repo, or the engine repo when cross-cutting, with the correction, the real instances, the proposed fix level and a concrete check. A class matching an open issue (ledger, then fingerprint search) gets a comment with the new instances; one whose issue was closed gets a new draft that says it recurred. One-offs are dropped and logged.
- **Privacy**: bodies quote the minimum and cite transcripts by file name and line. A class with any private source never goes to a public repo, and a body for one must pass `scripts/public-safety-check.sh`; otherwise the draft goes to the private config repo or is kept in the state dir and logged.
- **Status** (`bin/team-status`): a `miner` line for the last run and a `trust` line with the revert and fixed-within-14-days rates, from the miner's cached data (the last good run's when the newest failed).
- **Schedule** (`bin/team-schedule`): a weekly `dnw-team-miner` timer (systemd), LaunchAgent (launchd) and crontab line, Sundays at `miner_at` (default 03:30).
- **Config**: optional `$TEAM_CONFIG_DIR/miner.json` with `window_days`, `projects_dir` and `miner_at`.

## Non-goals
- Not a replacement for pstack `/correct` or `/reflect`: the draft issues feed them, and nothing here edits a rule, hook, lint or skill.
- Never adds `ready`, never edits or closes an issue, never merges. The owner (or the chief on his word) promotes a draft.
- No new keys in `config.json` and no change to `bin/team-lib.sh`: `miner.json` carries the settings.
- No transcript upload except the one headless pass under the owner's Claude account, and no private-source text in public issues.

## Impact
- Modified spec `software-team`: the scheduler requirement (three timers). Added: weekly correction miner, public-safe filing, trust numbers in status. Added rather than modified for status, because "Zero-token status" is already modified by `feat-39-team-topic-scope` and a second modification would conflict.
- Guard files: none. `bin/team-lib.sh`, `bin/team-dispatch` and `claude/agents/eng.md` are untouched, so `dnw-apply` does not alert. No guard hook or deny rule changes.
- For an unattended agent nothing changes. The miner sends fenced text to one tool-less model run and may create draft issues and comments in allowed repos with fixed labels; the model cannot choose labels, repos or quotes.
- Already-installed machines: `dnw-apply` installs the files; `team-schedule install` adds the weekly timer. Hosts need a checkout of this repo for `review-eval` and the safety check (symlink installs find it; copy installs set `TEAM_MINER_REPO`).
- Installers: only `bin/` and `claude/agents/` files are added, both in the managed set, so neither installer changes.
- Files: `bin/team-miner`, `bin/team-status`, `bin/team-schedule`, `claude/agents/miner.md`, `tests/team_miner_test.sh`, `tests/team_status_test.sh`, `tests/team_schedule_test.sh`, `tests/team_agents_test.sh`, `tests/help_flags_test.sh`, `docs/{team,scripts,skills,config,REFERENCE}.md`, `examples/team/miner.json`, `changelog.d/feat-42.md`.
