## How to run these work packages
**Contract.** `design.md` is the contract: config keys, commands, file formats, message formats, rendered permission lists and exit codes. A WP that must change one edits `design.md` and the spec delta in its own PR and says so.

**Outside this change:**
- feat-45 and feat-46 merge before WP1, because they share the config block of `bin/team-lib.sh` and feat-46 brings recursive defaults for nested objects.
- feat-46 also merges before WP7 and WP8.
- feat-42 merges before WP6.
- fix-39 is independent.

**Order inside this change:**
1. WP1 first.
2. Then WP2, WP3, WP4, WP5 and WP7 in parallel, each rebased on WP1.
3. WP6 after WP2, WP4 and WP5.
4. WP8 after WP2.
5. WP9 last.

**Ownership:**
- Each WP owns only the files listed under it.
- `docs/REFERENCE.md`, `docs/scripts.md` and `tests/help_flags_test.sh` are shared. Each WP adds only its own rows, cards and lines; rebase conflicts are line-level.
- No WP carries a changelog fragment. WP9 adds `changelog.d/feat-47.md` once.
- Each WP ticks its own boxes here.

**Every WP:**
- Write the tests first and see them fail. Then write the code.
- Run `bash tests/<suite>_test.sh` for each suite it touches, plus all of these:
  - `./tests/run-all.sh --only 'team_*'`
  - `bash tests/portability_test.sh`
  - `bash tests/docs_links_test.sh`
  - `./scripts/public-safety-check.sh`
  - shellcheck on changed scripts
- Shell rules:
  - `#!/bin/bash`, bash 3.2 and BSD tools.
  - None of `timeout`, `flock`, `readarray`, `declare -A`, `${x,,}`, `sed -i` without a suffix, `date -d` without a BSD branch, `stat -c` without a BSD branch, `sha256sum` without a `shasum -a 256` branch, or GNU-only flags.
  - Functions of 50 lines or fewer, early returns, no swallowed errors, no comments except vendor or protocol constraints with a link.

**Tests:**
- Tests build a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with `mktemp -d`. Never use fixed `/tmp` paths, because suites run in parallel.
- Fakes go on `PATH`: `gh`, `curl`, `claude`, `tmux`, `ccusage`, `systemctl`, `launchctl`, and a token command.
- Never the real home, the network or a real secret.
- Public repo: use placeholders only (`example-owner`, `o/app`, owner ID `123456789012345678`, token `fake-token-0123456789abcdef`).

**Review.** WP1 (`bin/team-lib.sh`), WP2 (`bin/team-chief`, `claude-notify.sh`), WP7 (writes notes) and WP8 (`chief.md`, the calendar guard, `dnw-apply`) change guard material. Expect `needs-human` from review and a human merge.

## WP1. Config, secrets and the owner DM
- **Files:** `bin/team-lib.sh` (the new config objects only), `bin/team-toolkit-lib.sh` (new), `bin/team-dm` (new), `examples/team/config.json`, `tests/team_toolkit_test.sh` (new), `tests/team_dm_test.sh` (new), `tests/team_lib_test.sh`, `tests/help_flags_test.sh`, `docs/config.md`, `docs/scripts.md`, `docs/REFERENCE.md`.
- **Depends on:** feat-45 and feat-46 on `main`.
- **Size:** about 700 lines.

- [ ] 1.1 Test (config):
  - defaults for every object
  - each key rule in the design's table, good and bad
  - an unknown key inside an object, named `<object>.<key>`
  - `latest` and `^20.1.3` refused for `ccusage_version`
  - `primary` refused for `agent_calendar_id`
  - each cross-key rule (brief, alerts and chief without `owner_id`; `github_mcp` without the chief, binary or version)
  - `examples/team/config.json` loads
- [ ] 1.2 Test (`team_secret`):
  - the command's first line, trimmed
  - empty command falls back to the env var
  - no source exits 3
  - non-zero exit, bad charset or empty output exits 1 with a message that does not contain the output
  - a sleeping command times out (use `TEAM_SECRET_SECONDS=1` in tests)
  - standard input is `/dev/null`
- [ ] 1.3 Test (helpers):
  - `team_run_timed` returns 143 on timeout and the command's own exit otherwise
  - `team_defang` covers backtick, `[`, `]`, `<`, `>`, `@`, `://`, control characters and clipping with `…`
  - `team_run_url` rejects a bad repo and a non-numeric id
  - `team_scope_list` prints the same repos as the coverage scope and records failures
  - `team_default_branch` makes one `gh` call, then reads the cache, and calls again after 24 hours
- [ ] 1.4 Test (`team-dm`):
  - DM open, then one post with `flags` 4 and `allowed_mentions.parse` `[]`
  - 5000 characters over 120 lines gives 3 posts of at most 1900 characters
  - more than 4 chunks gives the `… <n> more lines` line
  - a 429 is retried once, honouring `retry_after`
  - a failed open exits 1 with the HTTP code and no token
  - missing owner ID or token exits 3 with no request made
  - the token is only in `curl`'s `--config` standard input
  - `--test` and `-` (standard input) work
  - `--help` works
- [ ] 1.5 Implement the config checks, `bin/team-toolkit-lib.sh` and `bin/team-dm`.
- [ ] 1.6 Docs: the key table in `docs/config.md`; cards for `team-dm` and `team-toolkit-lib.sh` in `docs/scripts.md` and their rows in `docs/REFERENCE.md`; `help_flags_test.sh` lines; `examples/team/config.json` with every object at its defaults.

## WP2. Persistent chief session
- **Files:** `bin/team-chief` (new), `claude/hooks/claude-notify.sh`, `tests/team_chief_test.sh` (new), `tests/claude_notify_test.sh`, `tests/help_flags_test.sh`, `docs/scripts.md`, `docs/hooks.md` (the `claude-notify` card), `docs/REFERENCE.md`.
- **Depends on:** WP1.
- **Size:** about 950 lines.

- [ ] 2.1 Fakes:
  - `tmux` keeps a session file and records `new-session`, `kill-session`, `send-keys` and `attach`, and answers `has-session` and `display -p '#{window_activity}'`.
  - `claude` records argv, its environment (minus the real one) and cwd, then exits or sleeps on request.
  - `TEAM_CHIEF_POLL` is set to a fraction of a second.
- [ ] 2.2 Test (`session`):
  - the exact argv, with `--mcp-config` only when `github_mcp.enabled`
  - the variables set and removed, as the requirement lists
  - `access.json` exactly DM-only with one ID
  - `.env` mode 600 holding only `DISCORD_BOT_TOKEN=<fake>`
  - a token failure exits 1 before `claude` runs
  - disabled exits 3
  - state inside the workdir or a `write_paths` root exits 2
- [ ] 2.3 Test (`print`):
  - `print settings` equals a fixture copied from the design, paths in `//` form
  - auto and bypass modes are disabled
  - `print mcp` has the fixed args and a token placeholder
  - `print access` and `print command` change nothing on disk
- [ ] 2.4 Test (`run`):
  - starts a session when none exists
  - after the session ends, `.env` and `mcp.json` are deleted and a new session starts
  - five quick ends give one DM (fake `curl`) and a backoff
  - SIGTERM kills the session, cleans up, removes the pidfile and exits 0
- [ ] 2.5 Test (`restart`, `clear`, `attach`, `status`, `doctor`):
  - `restart --if-idle` skips when active and kills when idle
  - `clear` sends `-l /clear` then `Enter`
  - `status` prints no token, ID or home path
  - `doctor` prints each check from the design as `ok`, `warn` or `fail`:
    - `claude` 2.1.200 is `fail`
    - a standing `~/.claude/channels/discord/.env` is `warn`
    - an unreadable trust record or plugin record is `warn unknown`
    - exit 1 on any `fail`
- [ ] 2.6 Test (`claude-notify`): with `DNW_CHANNEL_RELAY=1`, `PermissionRequest` and `Notification` make no `curl` call and exit 0. `--message` still sends.
- [ ] 2.7 Implement `bin/team-chief` and the `claude-notify.sh` check.
- [ ] 2.8 Docs: the `team-chief` card (commands, paths, what is rendered, why the token lives in `.env`, exit codes) and its `REFERENCE.md` row; the relay note on the `claude-notify` card; `help_flags_test.sh` line.

## WP3. Spend snapshot and status lines
- **Files:** `bin/team-cost` (new), `bin/team-status`, `tests/team_cost_test.sh` (new), `tests/team_status_test.sh`, `tests/help_flags_test.sh`, `docs/scripts.md`, `docs/REFERENCE.md`.
- **Depends on:** WP1. Rebase over the `team-status` changes from feat-42 and feat-45.
- **Size:** about 600 lines.

- [ ] 3.1 Fake `ccusage`: `--version` and canned JSON in both the documented unified shape (`period`) and the `claude` shape (`date`), with per-project rows. The project field name sits in one variable in the script and one fixture, to adjust after check M9.
- [ ] 3.2 Test (`team-cost`):
  - a version mismatch exits 1 naming both versions and the install command, and makes no data call
  - the argv is exact, including `--offline` and the dates
  - a 60 second bound (shortened in tests)
  - an unknown shape exits 1 and writes nothing
  - model names are shortened
  - roles come from encoded roots, including a shared chief and librarian directory
  - `passes` comes from a fixture `brief/<date>.json`
  - money is rounded to cents
  - `--json` and `--no-write` work
  - the default date is yesterday
- [ ] 3.3 Test (`team-status`):
  - the cost line from the newest snapshot, `none yet` for an empty directory, no line without the directory
  - the `ci` line with 1 and with 4 open failures (3 named), `all green`, no line without the file
  - `--json` carries both
  - the fake `ccusage` and `gh` are never called
- [ ] 3.4 Implement.
- [ ] 3.5 Docs: the `team-cost` card and `REFERENCE.md` row; the `team-status` card's new lines; `help_flags_test.sh` line.

## WP4. CI failure alerts
- **Files:** `bin/team-ci-watch` (new), `tests/team_ci_watch_test.sh` (new), `tests/help_flags_test.sh`, `docs/scripts.md`, `docs/REFERENCE.md`.
- **Depends on:** WP1.
- **Size:** about 600 lines.

- [ ] 4.1 Test (seed and send):
  - the first run sets the watermark and sends nothing
  - a new failure on the default branch gives one DM with repo, workflow, branch, short SHA and the built run link
  - 7 failures give 5 entries and `and 2 more`
- [ ] 4.2 Test (state):
  - a repeated tick sends nothing
  - a later success closes `open`
  - a feature-branch failure is ignored
  - a `release` run on a tag is included
  - `seen` is capped at 500
  - writes are atomic (no partial file after a killed write)
- [ ] 4.3 Test (failures):
  - one repo's `gh` error lands in `errors` and the others still run
  - a scope failure skips that owner
  - every lookup failing exits 1
  - a send failure exits 1, keeps the runs out of `seen` and retries next tick
  - disabled exits 3
- [ ] 4.4 Test (hostile text): a hostile `displayTitle` and `workflowName` reach the payload defanged; no URL taken from `gh` output is sent.
- [ ] 4.5 Test (dry run): `--dry-run` prints the would-be DM and writes nothing.
- [ ] 4.6 Implement.
- [ ] 4.7 Docs: the `team-ci-watch` card and `REFERENCE.md` row; `help_flags_test.sh` line.

## WP5. Morning brief
- **Files:** `bin/team-brief` (new), `claude/agents/brief.md` (new), `tests/team_brief_test.sh` (new), `tests/team_agents_test.sh` (the `brief` checks only), `tests/help_flags_test.sh`, `docs/scripts.md`, `docs/skills.md` (agents), `docs/REFERENCE.md`.
- **Depends on:** WP1. It reads WP3, WP4 and WP7 output only through their documented files and `--json` forms. Tests write fixtures. A missing `team-cost` or `team-promote` is a section `unavailable (not installed)`.
- **Size:** about 1000 lines.

- [ ] 5.1 Test (collect):
  - each section ok and each failing (`unavailable (<reason>)`, still sent)
  - scope filtering drops a denied repo
  - `since`: none sent gives 24 hours; Friday to Monday gives Friday; more than 7 days is capped
  - CI from fresh `alerts/ci.json`, with a fallback to `gh` when the file is stale
  - todo and daily-log extraction
  - every section failing exits 1
- [ ] 5.2 Test (template):
  - header and order
  - every external field defanged
  - only built links, wrapped in `<>`
  - `max_items` caps with `+<n> more`
  - the footer counts sections ok and unavailable
  - no calendar section
- [ ] 5.3 Test (summary pass):
  - the argv flags are exact, including `--tools ""`, `--strict-mcp-config` and `--max-budget-usd`
  - the brief text is on standard input between fence lines and in no argument
  - cwd is an empty scratch directory
  - a valid summary is placed under the header and its cost recorded
  - each rejection (link, `://`, mention, fence, heading, 4 lines, 401 characters, error envelope, non-zero exit, nothing printed) drops it and records the reason
  - a timeout kills the pass
  - `summarise: false` never runs `claude`
- [ ] 5.4 Test (deliver):
  - both record files are written
  - `team-dm` is called with the file
  - a send failure exits 1 with `sent` false
  - `already sent` without `--force`, and `--force` sends again
  - `--dry-run` writes nothing and runs no `claude`
  - `--no-send` writes and does not send
  - `--show` prints the newest brief
  - disabled exits 3
- [ ] 5.5 Test (agents): `brief.md` has `name: brief`, `model: haiku`, the word `untrusted`, and the no-links and no-mentions rule.
- [ ] 5.6 Implement.
- [ ] 5.7 Docs: the `team-brief` card and `REFERENCE.md` row; the `brief` agent in `docs/skills.md`; `help_flags_test.sh` line.

## WP6. Timers
- **Files:** `bin/team-schedule`, `tests/team_schedule_test.sh`, `docs/scripts.md` (the `team-schedule` card).
- **Depends on:** feat-42 on `main`. WP2, WP4 and WP5 merged, because `need_scripts` checks the scripts exist.
- **Size:** about 500 lines.

- [ ] 6.1 Test (systemd):
  - brief `OnCalendar` built from `brief.days` and `at`, with `Persistent=true`
  - CI watch monotonic at `every_minutes`
  - chief service `Type=simple`, `Restart=always`, `ExecStart` running `team-chief run`, `ExecStop` running `team-chief stop`, enabled with `--now`
  - restart timer only when `restart_at` is set, with `--if-idle <n>`
  - `TEAM_CONFIG_DIR` set and `safe_path` applied
- [ ] 6.2 Test (launchd):
  - the brief's `StartCalendarInterval` array has one dict per day (Sunday is 0)
  - CI watch `StartInterval`
  - chief `RunAtLoad` and `KeepAlive`
  - the restart plist
  - every plist is bootstrapped
- [ ] 6.3 Test (cron): the brief day list, the CI watch line, the refusal for a non-divisor `every_minutes`, and the `@reboot` chief line with its note.
- [ ] 6.4 Test (feature off): `install` disables and deletes that feature's units, `remove` deletes all, and the dispatcher, librarian and miner units are unchanged.
- [ ] 6.5 Implement.
- [ ] 6.6 Docs: the `team-schedule` card.

## WP7. Staged fact promotion
- **Files:** `bin/team-promote` (new), `bin/team-librarian` (the call and the record field), `bin/team-lib.sh` (the `knowledge.promote_file` and `knowledge.auto_promote_sources` checks), `tests/team_promote_test.sh` (new), `tests/team_librarian_test.sh`, `tests/help_flags_test.sh`, `docs/scripts.md`, `docs/config.md`, `docs/REFERENCE.md`.
- **Depends on:** feat-46 on `main`, and WP1.
- **Size:** about 950 lines.

- [ ] 7.1 Test (config): `promote_file` must be inside a `write_paths` root and end in `.md`; `auto_promote_sources` refuses `email` and `web`; an unknown source is refused.
- [ ] 7.2 Test (parse and code):
  - entries are parsed in the design format
  - the code is stable across whitespace changes
  - an edit to title, fact, source, ref or staged changes the code
  - a malformed entry becomes `held invalid: <what>`
- [ ] 7.3 Test (gate):
  - an unconfirmed email entry is held
  - a terminal confirmation promotes it
  - a DM confirmation from the owner promotes it, with a fake `curl` returning DM history
  - the same text written by the bot or by another user ID is ignored
  - several codes in one message work
  - the cursor advances across pages
  - a DM read failure keeps the cursor and still applies terminal confirmations
  - an `auto_promote_sources` entry is promoted with `auto:<source>`
- [ ] 7.4 Test (checks):
  - each secret pattern holds the entry
  - a duplicate of a promoted fact is marked, and a confirmed duplicate bumps `last_verified`
  - a duplicate inside the staging file: the first one wins
- [ ] 7.5 Test (writes):
  - the appended block format is exact
  - status lines change
  - line-set preservation for both files
  - `after_write` runs once with the file, and its failure exits 1
  - the daily-log line
  - nothing is written on `--dry-run`
- [ ] 7.6 Test (refusals and output):
  - `confirmed.tsv` inside `write_paths`, or `promote_file` outside it, exits 2
  - unset files exit 3
  - `--list --json` shape, which WP5 and WP8 read
- [ ] 7.7 Test (librarian):
  - it runs `team-promote` after the lessons commit when both files are set, and not otherwise
  - a promote failure exits 1 with the lessons already pushed and `promote=` in the record
- [ ] 7.8 Implement.
- [ ] 7.9 Docs: the `team-promote` card and `REFERENCE.md` row; the two `knowledge` keys in `docs/config.md`; the librarian card note; `help_flags_test.sh` line.

## WP8. Chief agent, context, calendar guard and guard list
- **Files:** `claude/agents/chief.md`, `claude/hooks/team-chief-context.sh`, `claude/hooks/team-chief-calendar-guard.sh` (new), `bin/dnw-apply`, `tests/team_agents_test.sh` (the `chief` checks), `tests/team_hooks_test.sh`, `tests/team_calendar_guard_test.sh` (new), `tests/apply_test.sh`, `docs/hooks.md`, `docs/skills.md`, `docs/REFERENCE.md`.
- **Depends on:** feat-45 and feat-46 on `main`, and WP2.
- **Size:** about 700 lines.

- [ ] 8.1 Test (calendar guard):
  - create on the agent calendar with no attendees passes silently
  - create denies for `primary`, another ID, no `calendarId`, `attendees` or `attendeeEmails`
  - delete, respond and update are denied
  - other calendar tools get no output
  - non-chief input gets no output
  - unparseable input, a missing library or a broken config denies
  - the deny JSON shape is exact
- [ ] 8.2 Test (agents):
  - `chief.md` tools hold the Discord, Calendar and `mcp__dnw-github-ro__*` entries
  - no Gmail, browser, `Agent`, `update_event`, `delete_event` or `respond_to_event`
  - the frontmatter wires the guard with `|| exit 2`
  - the body mentions `confirm <code>`, `agent calendar`, `untrusted`, the staging format and `team-chief clear`
  - the body stays within feat-46's line cap, or the cap is raised with a reason
- [ ] 8.3 Test (cross-check): every Discord and Calendar tool allowed in `team-chief print settings` is in the chief's tools, and no tool denied there is.
- [ ] 8.4 Test (hook):
  - the four sections from fixture state files: brief summary marked model-written; CI failures defanged and capped at 10; spend line; staged counts and 5 lines
  - `not watched`, `none yet` and an unreadable file
  - no `gh`, `claude`, `ccusage` or `curl` call
  - exit 0 always
- [ ] 8.5 Test (apply): `bin/team-chief`, `team-chief-calendar-guard.sh` and `chief.md` changes each produce the audit line and the message.
- [ ] 8.6 Implement.
- [ ] 8.7 Docs: the calendar guard card and the new chief-context sections in `docs/hooks.md`; the chief card in `docs/skills.md`; `REFERENCE.md` rows.

## WP9. Narrative docs and release notes
- **Files:** `docs/team.md`, `docs/install.md` or `docs/operations.md`, `README.md` (when it lists team features), the team diagram (`docs/diagrams/`) when it shows the chief, `changelog.d/feat-47.md`, `TODO.md`, `PLAN.md`, this `tasks.md`.
- **Depends on:** WP1 to WP8.
- **Size:** about 300 lines.

- [ ] 9.1 `docs/team.md`:
  - a "Chief toolkit" section: what each tool does, the owner steps below, day to day (`team-chief status`, `attach`, `clear`; replying `confirm <code>`)
  - the Rule of Two table
  - the security model additions: DM-only static access, the token handling, asks in the relayed session, no browser or Gmail, calendar guard, `snyk-agent-scan`
  - "Move to another host"
- [ ] 9.2 Install and operations docs: the owner steps and checks below, and `team-chief doctor` as the first command.
- [ ] 9.3 Redraw the team diagram if it shows the chief's inputs.
- [ ] 9.4 `changelog.d/feat-47.md` (one line), and current `TODO.md` and `PLAN.md`.
- [ ] 9.5 `openspec validate feat-47-chief-toolkit --strict`, `openspec validate --all --strict`, the full suite, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`.

## Owner-only steps
No agent can do these. They need the owner's accounts, secrets or approval.
- [ ] O1 **Discord bot.**
  1. In the Discord Developer Portal, create an application.
  2. Under Bot, turn on **Message Content Intent** and turn **Public Bot** off.
  3. Reset the token and copy it.
  4. In the OAuth2 URL Generator, choose scope `bot` and Guild Install, and add the bot to a private server that only you are in. Discord only allows DMs between accounts that share a server.
  5. Turn on Developer Mode and copy your own user ID.
- [ ] O2 **Token and owner ID.**
  1. Put the token in your secret store.
  2. Set `discord.token_command` to a command that prints it unattended (see the design's Secrets section), and set `discord.owner_id`.
  3. Run `bash -lc 'team-dm --test'`, once now and once after a reboot.
- [ ] O3 **Plugin.**
  1. Install Bun and tmux.
  2. In a normal `claude` session, run `/plugin install discord@claude-plugins-official`.
  3. Do not run `/discord:configure`. If you did, delete `~/.claude/channels/discord/.env`.
  4. After check M3 passes, leave the plugin disabled in your own settings.
- [ ] O4 **Login and calendar.**
  1. Run `/login` with your claude.ai account on the host. The chief session does not use `CLAUDE_CODE_OAUTH_TOKEN`.
  2. Connect Google Calendar on claude.ai.
  3. Create a dedicated calendar for the agent and put its ID in `calendar.agent_calendar_id`.
- [ ] O5 **Workdir trust.** Trust the chief workdir once: `cd <workdir> && claude`, accept, exit. Frontmatter hooks are skipped in an untrusted folder.
- [ ] O6 **ccusage.** Run `npm install -g ccusage@20.1.3` and keep `cost.ccusage_version` at the same value. Bump both together.
- [ ] O7 **GitHub MCP (optional).**
  1. Download github-mcp-server v2.3.0 for your OS from the vendor's releases page and check it against the release checksums.
  2. Create a fine-grained token with read-only Actions, Issues and Metadata, and put it in the secret store.
  3. Scan the printed config (`team-chief print mcp`) with `uvx snyk-agent-scan@0.7.4` before enabling it. It needs `SNYK_TOKEN`. It sends tool descriptions to Snyk and starts the server, so give it the token for that one run.
  4. Only then set `github_mcp.enabled`.
- [ ] O8 **Turn it on.**
  1. Enable the features in `config.json`.
  2. Run `team-chief doctor` until it shows no `fail`.
  3. Run `team-schedule install`.
  4. On Linux, run `loginctl enable-linger "$USER"` once.
- [ ] O9 **Run checks M1 to M10** and record the results in `design.md` under "What was verified", in a small docs PR.

## Checks (owner, on the host, after O1-O8)
- [ ] M1 **`--channels` with `--agent chief`.** DM the bot "what's on the board". The chief answers in the DM from its board context.
- [ ] M2 **`/clear`.** Run `team-chief clear`, then DM again. The reply arrives, so the channel survived `/clear`.
- [ ] M3 **Plugin enabled per session.** With the plugin disabled in your settings, M1 still works, and a normal `claude` session lists no Discord server in `/mcp`.
- [ ] M4 **Rendered `ask` beats your `allow`.** Ask the chief to file a test issue. Discord shows a permission prompt with Allow and Deny. Deny it, and nothing is filed.
- [ ] M5 **Calendar.**
  - "What's on tomorrow?" lists events.
  - A block on the agent calendar asks first and is then created there.
  - An attendee or the primary calendar is denied by the guard.
- [ ] M6 **Bot DMs stay out of the session.** Run `team-brief --force`. The chief does not react to it.
- [ ] M7 **Queued `/clear`.** Run `team-chief clear` while the chief is mid-reply. The clear happens after the reply. If it does not, `clear` waits for an idle window, and the design changes in this PR.
- [ ] M8 **No embeds.** A brief or CI alert with a run link shows no preview card.
- [ ] M9 **ccusage shape.** `team-cost --date <yesterday>` matches the totals of `ccusage claude daily` for that day, and the roles look right. If the per-project field differs, fix the one variable named in 3.1.
- [ ] M10 **Doctor records.** `team-chief doctor` shows `ok`, not `warn unknown`, for the workdir trust and the plugin version. If either record path is wrong, fix it in the doctor.
