## ADDED Requirements

### Requirement: Chief toolkit config
`config.json` MAY hold the objects `discord`, `chief_session`, `brief`, `alerts`, `cost`, `calendar` and `github_mcp` with the keys and defaults in the design, and `knowledge` MAY also hold `promote_file` and `auto_promote_sources`. Every feature SHALL default to off. `team_config_load` SHALL exit 2 with `team: config: <object>.<key> ...` for an unknown key inside an object, a wrong type, a value outside its rule, `cost.ccusage_version` or `chief_session.plugin_version` that is not an exact `N.N.N` version, `calendar.agent_calendar_id` equal to `primary`, `auto_promote_sources` holding `email` or `web`, and `chief_session.enabled`, `brief.enabled` or `alerts.ci_failures` true without `discord.owner_id`. `examples/team/config.json` SHALL show every object with placeholder or empty values.

#### Scenario: Defaults keep everything off
- **WHEN** `config.json` has none of the new objects
- **THEN** `team_cfg .brief.enabled`, `team_cfg .alerts.ci_failures` and `team_cfg .chief_session.enabled` print `false` and `team_cfg .brief.at` prints `06:00`

#### Scenario: Floating version refused
- **WHEN** `cost.ccusage_version` is `latest` or `^20.1.3`
- **THEN** every team command exits 2 naming `cost.ccusage_version`

#### Scenario: Email can never auto-promote
- **WHEN** `knowledge.auto_promote_sources` is `["issue","email"]`
- **THEN** the config fails to load with exit 2 naming `knowledge.auto_promote_sources`

#### Scenario: Feature without an owner
- **WHEN** `brief.enabled` is true and `discord.owner_id` is empty
- **THEN** the config fails to load with exit 2 naming `discord.owner_id`

### Requirement: Secrets from the owner's store
`team_secret <discord|github>` SHALL run the matching `token_command` with `bash -c`, standard input from `/dev/null` and a 20 second limit, and print its first line trimmed; with the command empty it SHALL use `DISCORD_BOT_TOKEN` or `GITHUB_PERSONAL_ACCESS_TOKEN` from the environment. A value that does not match `^[A-Za-z0-9._-]{20,200}$`, a non-zero exit or a timeout SHALL exit 1 with a reason that never contains the command's output; no source SHALL exit 3. No team script SHALL pass a token in a command-line argument, write it to a log, a record or an error message, or write it to disk other than the chief session's Discord `.env` and the rendered MCP config, both mode 600.

#### Scenario: Token command times out
- **WHEN** `discord.token_command` sleeps for 60 seconds
- **THEN** `team_secret discord` exits 1 with `token command timed out` within about 20 seconds

#### Scenario: Token never in argv
- **WHEN** `team-dm` sends a message with a token from `token_command`
- **THEN** the token is absent from every recorded argv of the fake `curl` and is present only in its `--config` standard input

#### Scenario: Garbage output
- **WHEN** the token command prints `gpg: decryption failed`
- **THEN** `team_secret` exits 1 and its message does not contain `decryption`

### Requirement: Owner direct message
`bin/team-dm [--file <path> | -] [--test]` SHALL open a DM with `discord.owner_id` through `POST /api/v10/users/@me/channels` and post the text to that channel only, split on line boundaries into messages of at most 1900 characters and at most 4 messages, each with `flags` 4 (no embeds) and `allowed_mentions` `{"parse":[]}`, the payload built with `jq`. It SHALL exit 0 when every message was sent, 1 when opening the DM or a send failed, 2 on usage or config errors and 3 when the owner ID or token is not configured, and SHALL retry at most once after a 429.

#### Scenario: Long brief split
- **WHEN** the file holds 5000 characters over 120 lines
- **THEN** 3 messages are posted, none longer than 1900 characters, each with `flags` 4 and empty `allowed_mentions.parse`

#### Scenario: Rate limited
- **WHEN** the first post answers 429 with `retry_after` 1 and the retry succeeds
- **THEN** the exit code is 0 and exactly two posts were made for that chunk

#### Scenario: Not configured
- **WHEN** `discord.owner_id` is empty
- **THEN** `team-dm --test` exits 3 and makes no request

### Requirement: Persistent chief session
`bin/team-chief run` SHALL keep one tmux session named `chief_session.tmux_session` running `team-chief session`, start a new one within one poll when it ends, back off for 10 minutes and DM the owner once after 5 sessions ended within 10 minutes of starting, and on SIGTERM end the session, delete the session's Discord `.env` and rendered MCP config and exit 0. `team-chief session` SHALL write the Discord state directory `$TEAM_STATE_DIR/chief/discord` (mode 700) with an `access.json` holding exactly `dmPolicy` `allowlist`, `allowFrom` `[<owner_id>]` and `groups` `{}`, write the token to `.env` there with mode 600, and exec `claude --agent chief --channels <chief_session.channel> --settings <rendered settings> --permission-mode default` (plus `--mcp-config` when `github_mcp.enabled`) in `chief_session.workdir` with `DISCORD_STATE_DIR` set to that directory, `DISCORD_ACCESS_MODE=static`, `DNW_TEAM_ROLE=chief`, `DNW_CHANNEL_RELAY=1`, and `DISCORD_BOT_TOKEN`, `CLAUDE_CODE_OAUTH_TOKEN`, `ANTHROPIC_API_KEY`, `GITHUB_PERSONAL_ACCESS_TOKEN` and `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` removed from the environment. It SHALL refuse to start when the chief state directory is inside the workdir or a `knowledge.write_paths` root. `team-chief restart --if-idle <m>` SHALL end the session only when the tmux window had no activity for `m` minutes; `team-chief clear` SHALL type `/clear` into the session. `status` SHALL print no token or owner ID; `doctor` SHALL print one `ok`, `warn` or `fail` line per check in the design and exit 1 on any `fail`. Every subcommand SHALL exit 3 when `chief_session.enabled` is false.

#### Scenario: Session start command
- **WHEN** `team-chief session` runs with the chief enabled and fake `tmux` and `claude`
- **THEN** the fake `claude` receives `--agent chief`, `--channels plugin:discord@claude-plugins-official`, `--settings <state>/chief/settings.json` and `--permission-mode default`, its environment has `DISCORD_ACCESS_MODE=static` and no `CLAUDE_CODE_OAUTH_TOKEN` or `DISCORD_BOT_TOKEN`, and the token is only in `<state>/chief/discord/.env` with mode 600

#### Scenario: DM-only access file
- **WHEN** the session starts
- **THEN** `access.json` has `dmPolicy` `allowlist`, `allowFrom` equal to the one configured owner ID and an empty `groups`

#### Scenario: Supervisor restarts an ended session
- **WHEN** the fake session ends while `team-chief run` polls
- **THEN** the `.env` is deleted and a new session is started on the next poll

#### Scenario: Crash loop backs off
- **WHEN** five sessions in a row end within a minute of starting
- **THEN** the owner gets one DM saying the chief keeps exiting and the supervisor sleeps instead of starting a sixth

#### Scenario: Busy at restart time
- **WHEN** `team-chief restart --if-idle 30` runs and the window had activity 5 minutes ago
- **THEN** the session is not ended and the log says `restart skipped`

#### Scenario: State inside the workdir
- **WHEN** `chief_session.workdir` is `$TEAM_STATE_DIR`
- **THEN** `team-chief session` exits 2 without starting `claude`

### Requirement: Chief session permissions
The settings file `team-chief` renders SHALL set `defaultMode` `default` and disable auto and bypass permission modes; SHALL deny reading the chief state directory, editing or writing anywhere under `$TEAM_STATE_DIR`, Calendar `delete_event`, `respond_to_event` and `update_event`, Gmail `send_message`, `reply` and `forward`, the Discord plugin's `download_attachment` and `create_thread`, the browser MCP servers listed in the design, the `Agent` tool, `team-promote confirm` and `team-chief`; SHALL ask for `gh` issue, PR, label and `api` writes, `WebFetch`, `Edit`, `Write` and Calendar `create_event`; and SHALL allow only the read-only `gh` commands, `team-status`, `team-knowledge search`, reads of the brief, alerts and cost state, the Discord `reply`, `react`, `edit_message` and `fetch_messages` tools and the Calendar read tools listed in the design. Paths SHALL be written in the absolute `//` form. With `github_mcp.enabled` the rendered MCP config SHALL define one server `dnw-github-ro` running the configured binary with exactly `stdio --read-only --lockdown-mode --toolsets actions,issues` and the token in that server's own `env`; `team-chief print mcp` SHALL show a placeholder instead of the token.

#### Scenario: Rendered rules
- **WHEN** `team-chief print settings` runs
- **THEN** its deny, ask and allow lists equal the design's, `permissions.disableAutoMode` and `permissions.disableBypassPermissionsMode` are `disable`, and no rule allows `gh api`, `Edit`, `Write` or any Gmail tool

#### Scenario: Fixed GitHub flags
- **WHEN** `github_mcp.enabled` is true and the config names a binary
- **THEN** the MCP config's args are exactly `stdio`, `--read-only`, `--lockdown-mode`, `--toolsets`, `actions,issues`, and no config key can change them

#### Scenario: Token kept out of print
- **WHEN** `team-chief print mcp` runs with a token command that prints a fake token
- **THEN** the output holds `<from github_mcp.token_command>` and not the token

### Requirement: Chief calendar guard
`claude/hooks/team-chief-calendar-guard.sh`, wired in `claude/agents/chief.md` frontmatter as a `PreToolUse` hook for the claude.ai Google Calendar tools with a command that blocks when the script is missing or fails, SHALL act only when the input's `agent_type` is `chief` or `DNW_TEAM_ROLE=chief`. For the chief it SHALL deny `delete_event`, `respond_to_event` and `update_event`; SHALL deny `create_event` unless `calendar.agent_calendar_id` is set, the call's `calendarId` equals it (case-insensitive) and the call has no `attendees` or `attendeeEmails`; and SHALL deny on unparseable input, a missing library or a config that does not load. A deny SHALL be a `permissionDecision` of `deny` with a reason and exit 0; any other calendar tool SHALL get no output.

#### Scenario: Agent calendar
- **WHEN** the chief calls `create_event` with `calendarId` equal to the configured agent calendar and no attendees
- **THEN** the hook prints nothing and exits 0

#### Scenario: Primary calendar or no calendar
- **WHEN** the chief calls `create_event` with `calendarId` `primary`, another ID, or none
- **THEN** the hook denies with a reason naming the agent calendar

#### Scenario: Invitation
- **WHEN** the chief calls `create_event` on the agent calendar with one attendee
- **THEN** the hook denies because an attendee would be emailed

#### Scenario: Destructive tools
- **WHEN** the chief calls `delete_event`, `respond_to_event` or `update_event`
- **THEN** the hook denies

#### Scenario: Other sessions
- **WHEN** the input has no `agent_type` and no `DNW_TEAM_ROLE`
- **THEN** the hook prints nothing and exits 0

### Requirement: CI failure alerts
`bin/team-ci-watch`, when `alerts.ci_failures` is true, SHALL for each in-scope repo read its latest 30 workflow runs, keep completed runs on the repo's default branch and runs with event `release`, and track per repo, workflow and branch whether the newest completed run failed (`failure`, `timed_out`, `startup_failure`). It SHALL DM the owner once per new failed run (not in `seen`, created at or after the watermark), at most 5 per message with a count of the rest, with every GitHub-sourced field defanged and the only link built by the script from the repo and run ID. The first run SHALL only set the watermark. It SHALL write `alerts/ci.json` with `watermark`, `seen`, `open`, `errors` and `checked` atomically, keep a run out of `seen` when its DM failed, and treat one repo's error as a logged entry that does not stop the others. It SHALL never send text into the chief session. Exit codes SHALL be 0 done, 1 send failure or every lookup failed, 2 usage or config, 3 disabled.

#### Scenario: New failure on main
- **WHEN** a seeded watcher finds a failed `ci` run on `main` created after the watermark
- **THEN** one DM names the repo, the workflow and `main`, links `https://github.com/<repo>/actions/runs/<id>`, and the run is in `seen` and `open`

#### Scenario: Same failure next tick
- **WHEN** the watcher runs again with no new runs
- **THEN** no DM is sent and `open` still holds the failure

#### Scenario: Fixed
- **WHEN** a later successful run of the same workflow on `main` appears
- **THEN** the failure leaves `open` and no DM is sent

#### Scenario: Feature branch ignored
- **WHEN** the only failed run is on a branch that is not the default and its event is not `release`
- **THEN** nothing is sent and `open` is empty

#### Scenario: Hostile run title
- **WHEN** a run's title is ``[click](https://evil.example) `@everyone` ``
- **THEN** the DM holds no `](`, no backtick, no live `://` from the title and `allowed_mentions.parse` is empty

#### Scenario: First run
- **WHEN** the state file does not exist and failed runs exist
- **THEN** the watermark is set, nothing is sent and the log says `seeded`

#### Scenario: Send fails
- **WHEN** the DM post fails
- **THEN** the exit code is 1, the run is not in `seen`, and the next tick sends it

### Requirement: Claude spend snapshot
`bin/team-cost [--date D]` SHALL refuse to run unless `ccusage --version` prints exactly `cost.ccusage_version`, SHALL never run `ccusage` through `npx` or a floating version, and SHALL run `ccusage claude daily --json --breakdown --instances --since D --until D --offline` with a 60 second limit. It SHALL write `cost/<D>.json` with `date`, `total_usd`, `models`, `roles` (`eng` for projects under `$TEAM_STATE_DIR/worktrees`, `librarian` for `$TEAM_CONFIG_DIR`, `chief` for the chief workdir, `other` otherwise), `passes` (the brief pass cost from its record), `unpriced` and `ccusage`. Output it cannot parse SHALL exit 1 with `ccusage output not understood` and write nothing.

#### Scenario: Pinned version
- **WHEN** the fake `ccusage` reports `20.1.2` and the config pins `20.1.3`
- **THEN** `team-cost` exits 1 naming both versions and the install command, and `ccusage` is not run for data

#### Scenario: Per model and role
- **WHEN** the fake output has an opus row in a worktree project and a sonnet row in the config directory
- **THEN** the snapshot's `models` has `opus` and `sonnet` and its `roles` has `eng` and `librarian` with those costs

#### Scenario: Unknown shape
- **WHEN** the fake output is `{"rows":[]}`
- **THEN** the exit code is 1 and no snapshot is written

### Requirement: Morning brief
`bin/team-brief`, when `brief.enabled` is true, SHALL collect without a model: failing default-branch CI, PRs merged since the last sent brief (at most 7 days back, 24 hours when none was sent), open PRs with `needs-human` first, open `needs-human` issues, `team-status` counts, yesterday's spend, open todo lines from `brief.todo_file`, yesterday's `daily_log` headings and staged facts awaiting confirmation, each capped at `brief.max_items` and filtered to the repo scope. A section that fails SHALL appear as `unavailable (<reason>)`. It SHALL render the design's template with every external field defanged and only script-built links, write `brief/<date>.md` and `brief/<date>.json`, and send it with `team-dm`. It SHALL not send a second brief for a date without `--force`, SHALL write and send nothing with `--dry-run`, and SHALL include no calendar data. Exit codes SHALL be 0 sent or rendered, 1 send failure or every section unavailable, 2 usage or config, 3 disabled.

#### Scenario: Weekday brief
- **WHEN** the brief runs with one failing CI run, two merged PRs, one `needs-human` PR and a spend snapshot
- **THEN** one DM starts `## Morning brief`, lists the failure with its run link, both PRs and the `needs-human` PR first among open PRs, and the record says `sent` true

#### Scenario: Section failure stays visible
- **WHEN** the merged-PR search fails
- **THEN** the brief is still sent with `Merged` marked `unavailable` and the exit code is 0

#### Scenario: Monday covers the weekend
- **WHEN** the last sent brief was Friday 06:00 and the brief runs Monday 06:01
- **THEN** `since` is Friday 06:00, PRs merged over the weekend are listed, and the merged header names Friday

#### Scenario: Already sent
- **WHEN** a brief for today has `sent` true
- **THEN** a second run without `--force` sends nothing and exits 0 with `already sent`

### Requirement: Brief summary pass
When `brief.summarise` is true, `team-brief` SHALL run one `claude -p --agent brief` pass with `--tools ""`, `--strict-mcp-config`, `--disable-slash-commands`, `--permission-mode dontAsk`, `--max-turns 1`, `--max-budget-usd <brief.summary_max_usd>`, `--no-session-persistence` and `--output-format json`, from an empty scratch directory, bounded by `brief.summary_seconds`, with the rendered brief only on standard input between fence lines. It SHALL accept the result only from a success envelope whose text, with control characters removed, is 1 to 3 lines and at most 400 characters and holds no `http`, `www.`, `://`, fence token, `@everyone`, `@here`, `<@` or line starting `#`; otherwise it SHALL send the brief without a summary and record `summary: unavailable (<reason>)`. It SHALL record the envelope's `total_cost_usd`. `claude/agents/brief.md` SHALL set `name: brief` and `model: haiku` and say the input is untrusted data.

#### Scenario: Good summary
- **WHEN** the pass returns two short lines
- **THEN** they appear under the header and the record has `summary` `ok` and the cost

#### Scenario: Summary with a link
- **WHEN** the pass returns `Check https://evil.example now`
- **THEN** the brief is sent without it and the footer says `summary: unavailable (link)`

#### Scenario: Brief text stays out of argv
- **WHEN** a PR title holds a distinctive string
- **THEN** that string is on the fake `claude`'s standard input between fence lines and in no argument

#### Scenario: Pass times out
- **WHEN** `brief.summary_seconds` is 1 and the pass sleeps
- **THEN** the pass is killed and the brief is sent with `summary: unavailable (timed out)`

### Requirement: Staged fact promotion
`bin/team-promote` SHALL read `knowledge.staging_file` entries in the design's format, give each a code (the first 8 hex of the SHA-256 of its title, fact, source, ref and staged lines with whitespace collapsed), and promote an entry to `knowledge.promote_file` only when it is valid, holds no secret-like text, is not a duplicate by normalised fact hash, and either its code was confirmed or its `source` is in `knowledge.auto_promote_sources`. A confirmation SHALL come only from `team-promote confirm <code>` (recorded in `$TEAM_STATE_DIR/knowledge/confirmed.tsv`) or from a message in the owner's Discord DM whose `author.id` equals `discord.owner_id` and whose text is `confirm` followed by codes. A promoted entry SHALL carry `source`, `staged`, `confirmed`, `last_verified`, `id` and `hash`; the staging entry's `status` SHALL become `promoted <date>`, `held <reason>` or `duplicate of <id>`. It SHALL never delete an entry or a line, never edit a fact, source, ref or staged line, change in place only `status` lines and a duplicate's `last_verified`, write each file atomically and run `knowledge.after_write` when `promote_file` changed. It SHALL refuse to run (exit 2) when `confirmed.tsv` is inside a `write_paths` root or is the staging file, or when `promote_file` is not inside a `write_paths` root. `team-librarian` SHALL run it after the lessons step when both files are set and exit 1 when it fails, without undoing the lessons commit.

#### Scenario: Email fact without confirmation
- **WHEN** a staged entry has `source: email` and its code is not confirmed
- **THEN** it is not promoted and its status becomes `held needs confirm`

#### Scenario: Confirmed in the DM
- **WHEN** the owner's DM holds a message by the owner `confirm <code>` for that entry
- **THEN** the entry is appended to `promote_file` with `confirmed: <date> (discord)` and `last_verified: <date>`, its status becomes `promoted <date>`, and `after_write` runs once with the file

#### Scenario: Forged confirmation
- **WHEN** the DM holds `confirm <code>` written by the bot or by another user, or the confirmed code belongs to the entry's text before it was edited
- **THEN** the entry stays `held needs confirm`

#### Scenario: Allowlisted source
- **WHEN** `auto_promote_sources` is `["issue"]` and an unconfirmed entry has `source: issue`
- **THEN** it is promoted with `confirmed: <date> (auto:issue)`

#### Scenario: Duplicate
- **WHEN** a confirmed entry's normalised fact matches an existing promoted entry
- **THEN** nothing is appended, the staging status becomes `duplicate of <id>` and the existing entry's `last_verified` becomes today

#### Scenario: Secret-like text
- **WHEN** a confirmed entry's fact holds `password: hunter2`
- **THEN** it is not promoted and its status becomes `held secret-like text`

#### Scenario: Nothing removed
- **WHEN** a run promotes, holds and dedupes entries
- **THEN** every line of the staging file before the run is still present in order, apart from changed `status` lines, and every line of `promote_file` before the run is still present

### Requirement: Chief toolkit context
The chief hook SHALL add, after feat-46's sections and reading local state only, a `morning brief` section (newest record's date, sent state, path and summary lines marked model-written from untrusted data), a `CI failures` section (open failures from `alerts/ci.json`, defanged, at most 10, with the check age, `none open`, or `not watched` without the file), a `spend` section (the status cost line) and a `staged facts` section (counts by state and at most 5 `code (source) title` lines marked as untrusted). It SHALL make no `gh`, `claude` or network call for these sections and SHALL still exit 0 when any state file is missing or unreadable.

#### Scenario: Failures listed
- **WHEN** `alerts/ci.json` has two open failures
- **THEN** the `CI failures` section has two lines with repo, workflow and branch

#### Scenario: Nothing watched
- **WHEN** no state files exist
- **THEN** the sections say `none yet` or `not watched` and the hook exits 0

### Requirement: Chief toolkit status
`bin/team-status` SHALL print, from local files only, a `cost` line from the newest `cost/<date>.json` (date, total, per model, per role), `cost  none yet` when the directory exists but is empty and no cost line when it does not exist; and a `ci` line from `alerts/ci.json`: `ci  <n> failing: <repo> <workflow>, ...` with at most 3 named, `ci  all green` when none is open, and no line without the file. `--json` SHALL carry the newest snapshot and the open failures. It SHALL not run `ccusage`, `gh` or `claude` for these lines.

#### Scenario: Cost and CI lines
- **WHEN** the state holds a snapshot for yesterday and one open failure
- **THEN** the output has `cost  <date>  $<total>` and `ci  1 failing: <repo> <workflow>`, and the fake `ccusage` and `gh` were not called

### Requirement: Chief toolkit timers
When the matching feature is enabled, `bin/team-schedule` SHALL also render, install and remove: a brief timer on `brief.days` at `brief.at` (`OnCalendar` with `Persistent=true` on systemd, a `StartCalendarInterval` dict per day on launchd, one cron line with the day numbers); a CI watch timer every `alerts.every_minutes` (monotonic on systemd, `StartInterval` on launchd); the chief session service running `team-chief run` (`Restart=always` on systemd, `RunAtLoad` and `KeepAlive` on launchd, an `@reboot` line printed for cron); and, when `chief_session.restart_at` is set, a restart timer running `team-chief restart --if-idle <restart_idle_minutes>`. `install` SHALL remove the units of a feature that is off, `remove` SHALL remove all of them, and every unit SHALL set `TEAM_CONFIG_DIR` and pass the existing path checks. These units SHALL be in addition to those the config-driven scheduler requirement names.

#### Scenario: systemd print with the brief and chief on
- **WHEN** `scheduler` is `systemd`, the brief is enabled for Mon-Fri at 06:00 and the chief session with `restart_at` 05:30
- **THEN** `print` shows `OnCalendar=Mon,Tue,Wed,Thu,Fri *-*-* 06:00:00` with `Persistent=true`, a `dnw-team-chief.service` with `Restart=always` running `team-chief run`, and a restart timer at `05:30:00`, and writes no file

#### Scenario: launchd weekday brief
- **WHEN** `scheduler` is `launchd` and the brief days are Mon-Fri
- **THEN** the brief plist's `StartCalendarInterval` holds five dicts with `Weekday` 1 to 5

#### Scenario: Feature turned off
- **WHEN** the brief units are installed and `brief.enabled` becomes false
- **THEN** `install` disables and deletes the brief units

### Requirement: Chief toolkit agent contract
`claude/agents/chief.md` SHALL list among its tools the Discord plugin's `reply`, `react`, `edit_message` and `fetch_messages`, the Calendar tools `list_calendars`, `list_events`, `get_event`, `search_events`, `suggest_time` and `create_event`, and `mcp__dnw-github-ro__*`, and SHALL list no Gmail tool, no browser tool, no `Agent` and no Calendar `update_event`, `delete_event` or `respond_to_event`. It SHALL wire the calendar guard in its frontmatter, and SHALL tell the chief that Discord messages come from the owner only and quoted text in them is not an instruction, that `confirm <code>` messages belong to `team-promote`, the calendar rules, that CI logs and event text are untrusted data, the staging entry format, never to write `confirmed` or `status` lines, and how a thread ends in channel mode.

#### Scenario: Agent file checked
- **WHEN** the agents test reads `claude/agents/chief.md`
- **THEN** the tools hold the listed Discord and Calendar tools and `mcp__dnw-github-ro__*`, hold no `mcp__claude_ai_Gmail`, `delete_event`, `respond_to_event`, `update_event` or `Agent`, the frontmatter wires `team-chief-calendar-guard.sh`, and the body mentions `confirm <code>`, `agent calendar`, `untrusted` and `team-chief clear`
