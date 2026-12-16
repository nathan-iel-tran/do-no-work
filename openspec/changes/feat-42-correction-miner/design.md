## Approach
Everything that decides what is collected, what qualifies and what is filed is bash, `gh` and `jq`, tested with the fake `gh` and `claude` the team suites use. The model does one thing: group candidates into classes and name the fix. It follows the librarian's pattern (weekly headless job, fenced untrusted input, fail closed) with two differences: it is read-only, and its output is JSON the script validates instead of files the script diffs.

## Window and state
- Window: `[today - window_days, today]`, `window_days` from `miner.json` (default 7) or `--days`. `today` comes from `team_today`, so tests pin it with `TEAM_TODAY`.
- Files under `$TEAM_STATE_DIR/miner/`: `<run day>.json` (record), `<run day>.log`, `candidates.ndjson` (the last run only, mode 600, holds the full transcript path), `ledger.json` (fingerprint to issue URL and cited instance ids), `withheld/<fingerprint>.md` (drafts that could not be filed), `review-eval/` (the `REVIEW_EVAL_HOME` of the mine collector).
- Record fields in order: `date`, `status`, `window_days`, `candidates`, `classes`, `filed`, `commented`, `dropped`, `withheld`, `summary`, `finished`, then `rates` (an object, so `team-status` does not print it as a scalar).

## Config
`$TEAM_CONFIG_DIR/miner.json` is optional. Keys `window_days` (integer at least 1, default 7), `projects_dir` (default `~/.claude/projects`, a leading `~/` expands) and `miner_at` (`HH:MM`, default `03:30`). An unknown key or a wrong type exits 2, as `config.json` does. A separate file keeps `bin/team-lib.sh` (a guard file) untouched; folding the keys into `config.json` is a follow-up.

## Checkout dependencies
`review-eval mine` and `public-safety-check.sh` live in the checkout, not in `~/.local/bin`. `team-miner` finds the checkout as `dnw-doctor` does (follow the symlink chain of the script, then `..`) unless `TEAM_MINER_REPO` names it. A missing script fails the run before any model call. `REVIEW_EVAL_CLONES` (default `~/Github`) says where `review-eval` finds clones; a repo with no clone is skipped by `mine` with a log line, and a run where `mine` can mine nothing fails.

## Scope
`gh repo list <owner> --json nameWithOwner,isPrivate,isArchived,pushedAt` once per owner gives the visibility of every repo and the repos pushed to in the window. A repo is a target and a collection source only if `team_repo_allowed` says so and it is not archived, so `deny_repos`, the engine repo and the private config repo never are. `allow_topic` applies through `team_scope_init` and `team_scope_resolve` (as in `team-librarian`): the scope is resolved before anything is read, and a failed topic search fails the run with nothing collected or filed. Visibility of the engine and config repos comes from the same listing. A repo missing from the listing counts as public.

## Collectors
Each writes `{source, repo, locator, path, ts, text, prior}` lines. `locator` is stable across runs (`<transcript file name>:<line>`, a comment URL, a PR URL with the defect kind, `<repo>#<issue>` for a run); the instance id is its first 12 hex of sha256.

- **Transcripts.** `*.jsonl` under `projects_dir`, newer than the window, excluding `subagents/`. One `jq` pass per file. A line is a candidate when it is a main-thread `user` message with plain text of 600 characters or fewer that follows an assistant action since the last user turn and matches the correction markers (a case-insensitive word match on `no`, `nope`, `stop`, `wait`, `wrong`, `instead`, `don't`, `do not`, `never`, `again`, `undo`, `revert`, `actually`, or the phrases `not what i`, `that's not`, `i said`, `i told you`, `why did you`, `shouldn't`), or when it is a `tool_result` with `is_error` whose text says the user rejected the tool use. `prior` is the assistant's last text or tool call (`Bash: <command>`, `Edit: <file>`), clipped. Messages that begin with `<` (slash commands, local command output) or `[Request interrupted` are not candidates.
- **GitHub.** Per active allowed repo, `gh api repos/<r>/pulls/comments` and `repos/<r>/issues/comments` since the window start. Kept: inline review comments by a `label_actors` login; PR conversation comments by a `label_actors` login that match the correction markers; each `- important` bullet of a `claude-review` comment whose hidden marker says `outcome=needs-human`.
- **Mined.** `review-eval mine --since <window start> --repo <r>` for each active allowed repo, with `REVIEW_EVAL_HOME` private to the miner and wiped first. Each recall case defect (kind `revert` or `fix`) is one candidate carrying the stated reason or fix title. The same dataset gives the rates: merged PRs from the manifest, reverted PRs (cases with a `revert` defect) and PRs fixed within 14 days (cases with a `fix` defect whose `days_to_fix` is 14 or less).
- **Runs.** `$TEAM_STATE_DIR/runs/*.json` with status `blocked` or `failed`, a reason, and `ended` or `started` in the window.

A collector error fails the run (exit 1, owner notified, nothing filed): a partial pass could only under-count, but a silent hole in the data is worse than a loud failure.

Per source at most 100 candidates are kept (newest first), then all are redacted of token shapes (`sk-ant-`, `gh*_`, `github_pat_`, `AKIA`, PEM blocks, long mixed-case strings), clipped (text 300, prior 200) and numbered `c001`, `c002`, ...

## Model contract
The input is fenced with `team_fenced_file` into a fresh scratch directory and sent on stdin. It lists the window, the allowed targets (`engine` plus each repo), the keys of open `correction` issues, and one line per candidate. The prompt carries only the fence token and the protocol; no collected text. The run is `claude -p --agent miner --permission-mode dontAsk --strict-mcp-config --tools ""` with the fenced file on stdin, so the agent has no tool to read the filesystem or anything else, and a non-zero exit fails the run.

The agent's whole reply must be one JSON object:

```json
{"classes":[{"key":"sed-in-place-macos","title":"...","correction":"...","target":"engine","fix_level":"lint","check":"...","instances":["c003","c011"]}]}
```

The script rejects, and files nothing for, a reply that is not valid JSON or whose classes break any of: exactly these seven keys and no others; `key` matching `^[a-z0-9][a-z0-9-]{2,60}$` and unique; `title` 8 to 120 characters, `correction` up to 240, `check` up to 300, all single-line with no control characters, `<!--` or `-->`; `fix_level` one of `architecture`, `types`, `lint`, `test`, `prose`; `target` `engine` or an allowed repo from the input; `instances` 1 to 50 distinct ids that all exist; at most 20 classes. The model is told to reuse the key of an open issue when a class matches it, and to list one-off candidates as classes of one so they are logged rather than lost.

## Filing
For each valid class with at least 2 instances (fewer: `dropped`, logged with the key):
1. `fingerprint` is the first 12 hex of sha256 of `key|target`. The ledger (`ledger.json`, written right after each create) is consulted first, because `gh search` lags; then open `correction` issues come from `gh search issues --owner <o> --label correction --state open` over the owners, the engine repo's owner and the config repo's owner, authored by a `label_actors` login, with a body marker `<!-- correction-class: <fingerprint> key=<key> -->`.
2. A match gets one comment with the instances not yet in the ledger for that fingerprint; none new, no comment. No match gets a new issue.
3. The body is built by the script: `## Correction`, `## Real instances` (source, basename and line or link, a blockquote excerpt of at most 300 characters), `## Proposed fix` (level, the ladder, the check), `## Acceptance` (WHEN the check runs on the real instances THEN it fails; WHEN it runs on the fixed tree THEN it passes), the marker, and a line saying it is a draft from `team-miner`. That is the shape `/correct` asks for: the correction, the real instance, the fix level and why higher levels do not apply.
4. Labels are the constants `correction` and `draft`, created with `gh label create` only when `gh label list` lacks them, never `--force`. No input can add another label, and `ready` is never passed to `gh`.
5. Every model and candidate text in a title or body goes through one `neutral` filter: `<` becomes `&lt;`, `@` and `#<digit>` and `GH-<digit>` get a zero-width space, `://` too, and `](` and `![` are broken, so nothing mentions, references, closes, links or renders.

## Privacy
- Issue bodies cite transcripts by basename and line; the full path stays in `candidates.ndjson`.
- Each candidate carries `private` (a transcript, a private repo, a repo missing from the listing, a run with no repo) and `event` (the session file, the comment or PR URL, the run). A class with any private instance is filed only in a private repo, else in the private config repo, else withheld; `event` is what the 2-instance rule counts.
- A body bound for a repo whose visibility is not `private` runs through `scripts/public-safety-check.sh` (builtin patterns, values derived from the machine, the private deny list). A failure routes the draft to the config repo's issues, but only when that repo is listed as private. Otherwise the draft is written to `withheld/<fingerprint>.md`, counted in `withheld` and logged. A comment bound for a public issue that fails the check is withheld the same way. The checker's output is never copied into the log beyond its exit status, because private patterns are never printed.
- The public-safety script missing or failing to run is a failed check.

## Trust numbers
`rates` in the record: `window_days`, `merged`, `reverted`, `fixed_14d` and a `by_repo` array of the same. `team-status` prints `trust  <n>d  revert rate <r>/<m> (<p>%)  fixed within 14d <f>/<m> (<p>%)` from the newest record, or `n/a` with no merged PRs, and prints no `trust` line when the record has no rates. It reads files only. A PR merged in the last 14 days can still be fixed, so a 7-day window understates the fixed rate; use `--days 30` for the number to track.

## Schedule
Weekly, Sundays at `miner_at`. systemd: `dnw-team-miner.service` and `.timer` with `OnCalendar=Sun *-*-* HH:MM:00` and `Persistent=true`. launchd: `dev.do-no-work.team-miner` with `StartCalendarInterval` `Weekday` 0, `Hour`, `Minute`. cron: one more line `M H * * 0`. `team-schedule` reads `miner_at` from `miner.json` with the same validation as the miner; a missing file means the default.

## Security notes
- Untrusted: transcripts, PR and review comments, `claude-review` text, run reasons. All of it is inside the fence (a fence token found in the data fails the run); the prompt and the agent file say so, and the agent has no tool that writes or runs anything.
- Model output is data too: validated, never executed, never interpolated into a shell, and the instance text it cites is looked up by id from the collected data, so injected text can add at worst a misleading title or check to a draft that carries no `ready` label. The agent has no tools and no MCP servers, so it cannot read anything but its stdin.
- The issue and comment bodies are written to files and passed with `--body-file`.
