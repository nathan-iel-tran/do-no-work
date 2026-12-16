## Approach
Everything that decides what is collected, what qualifies and what is filed is bash, `gh` and `jq`, tested with the fake `gh` and `claude` the team suites use. The model only groups candidates into classes and names the fix. Like the librarian: headless, fenced untrusted input, fail closed; unlike it, the agent has no tools and its output is JSON the script validates.

## Window, state and config
- Window `[today - window_days, today]` from `miner.json` (default 7) or `--days`; `today` is `team_today`, so tests pin it with `TEAM_TODAY`.
- State under `$TEAM_STATE_DIR/miner/`: `<run day>.json` (record), `<run day>.log`, `candidates.ndjson` (last run, mode 600, holds the full transcript path), `ledger.json` (fingerprint to issue URL and cited instance ids, written right after each create), `last-good.json` (date and rates of the last run that finished), `withheld/<fingerprint>.md`, `review-eval/`.
- `$TEAM_CONFIG_DIR/miner.json` is optional: `window_days` (integer at least 1), `projects_dir` (default `~/.claude/projects`) and `miner_at` (`HH:MM`, default `03:30`). An unknown key or wrong type exits 2. A separate file keeps `bin/team-lib.sh` (a guard file) untouched; folding the keys into `config.json` is a follow-up.
- `review-eval mine` and `public-safety-check.sh` live in the checkout: found as `dnw-doctor` does, or `TEAM_MINER_REPO`. A missing script fails the run before any model call.

## Scope
`gh repo list <owner>` once per owner gives each repo's visibility and push time. A repo is a target and a source only if `team_repo_allowed` says so and it is not archived, so `deny_repos`, the engine repo and the config repo never are. `allow_topic` is resolved with `team_scope_init` and `team_scope_resolve` before anything is read; a failed topic search fails the run. A repo missing from the listing counts as public as a target (so the safety check applies) and as private as a source.

## Collectors
Each writes `{source, repo, locator, ts, text, prior}`; `locator` is stable across runs and its first 12 hex of sha256 is the instance id.
- **Transcripts.** `*.jsonl` under `projects_dir` newer than the window, not `subagents/`. A main-thread user message of at most 600 characters that follows an assistant action and matches the correction words (`no`, `stop`, `wrong`, `don't`, `never`, `again`, `revert`, `i said`, ...), or a rejected tool result. Slash commands and interrupts are not candidates.
- **GitHub.** Per active allowed repo, PR review comments and PR conversation comments by a `label_actors` login, and each `important` bullet of a `claude-review` comment with `outcome=needs-human`.
- **Mined.** `review-eval mine` with a private `REVIEW_EVAL_HOME`: each revert or fix defect is a candidate, and the same dataset gives the trust numbers.
- **Runs.** `blocked` and `failed` records in `$TEAM_STATE_DIR/runs` in the window.

A collector error fails the run (exit 1, owner notified, nothing filed). At most 100 candidates per source, redacted of token shapes, clipped and numbered `c001`, ...

## Model contract
The fenced input (window, targets, open class keys, one line per candidate) goes to `claude -p --agent miner --permission-mode dontAsk --strict-mcp-config --tools ""` on stdin; the prompt carries only the fence token and the protocol. The reply is one JSON object `{"classes":[...]}`; each class has exactly `key` (unique, `^[a-z0-9][a-z0-9-]{2,60}$`), `title` (8 to 120), `correction` (up to 240), `target` (`engine` or an allowed repo), `fix_level` (`architecture`, `types`, `lint`, `test`, `prose`), `check` (up to 300) and `instances` (1 to 50 existing ids), single-line, no `<!--`. Anything else exits 1 and files nothing.

## Filing
For a class with at least 2 distinct source events (fewer: dropped and logged):
1. The fingerprint is the first 12 hex of sha256 of `key|target`, in a body marker `<!-- correction-class: <fp> key=<key> -->`. The ledger is consulted first (search lags), then `gh search issues --label correction --state open` by a `label_actors` login.
2. A ledger issue is checked for state (the open search result, else `gh issue view`; a failed lookup fails the run, but a not-found issue counts as closed and is logged). Open: one comment with the instances not yet in the ledger, none if nothing is new. Closed: the class recurred, so with 2 distinct events among the uncited instances a new draft says `Recurred after <url>` (a private closed draft is never linked from a public one), else the class is dropped. No match: a new issue.
3. The script builds the body: correction, real instances (source, basename and line or link, excerpt of at most 300 characters), proposed fix, acceptance, the marker. Every model or candidate text goes through one `neutral` filter so nothing mentions, references, closes, links or renders.
4. Labels `correction` and `draft` are matched case-insensitively against the repo's labels, created only when missing, never `--force`. `ready` is never passed to `gh`.

## Privacy
- Bodies cite transcripts by basename and line; the full path stays in `candidates.ndjson`.
- Each candidate has `private` (a transcript, a private repo, a repo missing from the listing, a run) and `event` (session file, comment or PR URL, run), which the 2-event rule counts. A class with any private instance is filed only in a private repo, else the private config repo, else withheld; for a comment, anything but an explicit `false` from the visibility check counts as private.
- A body bound for a public repo also passes `scripts/public-safety-check.sh`; a failure or a checker that cannot run routes it to the config repo (only if listed private) or to `withheld/`. The checker's output is never logged.

## Trust numbers
`rates` in the record: `window_days`, `merged`, `reverted`, `fixed_14d`, `by_repo`. `team-status` prints `trust  <n>d  revert rate <r>/<m> (<p>%)  fixed within 14d <f>/<m> (<p>%)` (`n/a` with no merged PRs). When the newest record has no rates it prints those of `last-good.json` with `as of <date>`, and a failed newest run adds `run <date> failed`. It reads files only. A 7-day window understates the fixed rate; use `--days 30` to track it.

## Schedule
Weekly, Sundays at `miner_at`. systemd: `dnw-team-miner.service` and `.timer` with `OnCalendar=Sun *-*-* HH:MM:00` and `Persistent=true`. launchd: `dev.do-no-work.team-miner` with `StartCalendarInterval` `Weekday` 0, `Hour`, `Minute`. cron: one more line `M H * * 0`. `team-schedule` reads `miner_at` from `miner.json` with the same validation as the miner; a missing file means the default.

## Security notes
- Untrusted: transcripts, comments, `claude-review` text, run reasons, all inside the fence; a fence token in the data fails the run. The agent has no tools and no MCP servers.
- Model output is data: validated, never executed, never put in a shell, and cited instance text is looked up by id from the collected data. Bodies go through `--body-file`.
