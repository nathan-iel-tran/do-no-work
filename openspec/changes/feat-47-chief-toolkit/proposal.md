## Why
The chief of staff (`claude --agent chief`) only works while the owner sits at a terminal with it. The owner approved five tools so it can run all day and keep the owner informed when away:
1. A Discord channel into the live chief session, from the owner's own DMs only.
2. A weekday morning brief.
3. CI and deploy failures pushed to the owner.
4. Daily Claude spend per model and role.
5. A promotion path for the facts the chief stages (feat-46 `knowledge.staging_file`).

Each one adds untrusted input, private data or an outbound action to a session that already has some of them. So each one is placed against Meta's Agents Rule of Two, and the session that holds all three keeps a human on every outbound action.

## What Changes
- **Persistent chief with a Discord channel** (`bin/team-chief`, new). A supervisor keeps one tmux session running `claude --agent chief --channels plugin:discord@claude-plugins-official` with settings it renders per start.
  - The Discord access file is static. It is DM-only: `dmPolicy` `allowlist`, `allowFrom` is exactly the owner's user ID, and `groups` is `{}`. It runs with `DISCORD_ACCESS_MODE=static`, so the model cannot pair anyone.
  - The bot token comes from the owner's secret store at each start. It goes into a mode-600 file in a state directory the chief may not read. It is never in config, argv or the session environment.
  - The rendered permissions ask before every public or state-changing action; only a reply to the owner's own DM goes without a prompt. They deny Calendar delete, respond and update, Gmail send, reply and forward, and every browser tool. They disable auto and bypass modes.
  - `/clear` and a nightly restart (`chief_session.restart_at`) reload state through the existing `team-chief-context` SessionStart hook.
  - systemd and launchd units come from `team-schedule`.
- **Owner DM** (`bin/team-dm`, new). A zero-token sender to the owner's Discord DM through the same bot, over the REST API.
  - Embeds and mentions are suppressed.
  - Untrusted fields are defanged.
  - Messages are split under Discord's 2000-character limit.
  - The plugin ignores bot-authored messages, so these DMs never become chief input.
- **CI failure alerts** (`bin/team-ci-watch`, new). A zero-token timer reads the latest Actions runs on each in-scope repo's default branch, plus release runs.
  - It DMs each new failure once.
  - It keeps the open failures in state for the brief, `team-status` and the chief hook.
  - Nothing is pushed into the live session.
- **Spend** (`bin/team-cost`, new). It runs the pinned `ccusage` (exact version from config, never `latest`) for one day per model and per role (`eng`, `librarian`, `chief`, `other`). It writes a snapshot. `team-status` prints the newest snapshot without running anything.
- **Morning brief** (`bin/team-brief`, `claude/agents/brief.md`, new). At `brief.at` (default 06:00) on `brief.days` (default Mon-Fri), a zero-token collector gathers:
  - PRs merged since the last brief.
  - Open PRs and `needs-human` items.
  - Failing default-branch CI.
  - `team-status`.
  - Open todo lines and the daily log.
  - Yesterday's spend.
  - Staged facts waiting for confirmation.

  It renders a template. One optional headless pass with no tools adds a three-line "first things" summary; the script rejects any URL, mention or fence in it. The brief is DMed to the owner. It is calendar-free. The interactive chief reads the calendar on request.
- **Calendar for the chief** (`claude/agents/chief.md`, `claude/hooks/team-chief-calendar-guard.sh`, new). The chief gets the claude.ai Google Calendar read tools and `create_event`. A frontmatter guard allows `create_event` only on `calendar.agent_calendar_id` and only with no attendees. Delete, respond and update are not granted and are denied.
- **Read-only GitHub MCP** (optional, `github_mcp.enabled`). `team-chief` adds `github-mcp-server stdio --read-only --lockdown-mode --toolsets actions,issues` under a server name that cannot collide with the owner's own servers. The binary is pinned, and a read-only token comes from the secret store. Issue, PR and log text stays untrusted.
- **Staged fact promotion** (`bin/team-promote`, new; run nightly by `team-librarian`). It moves staged entries into `knowledge.promote_file` with `source`, `confirmed` and `last_verified`.
  - The promotion is deterministic.
  - An entry is promoted only when the owner confirmed its exact text, or its source is in `knowledge.auto_promote_sources`. That list can never hold `email` or `web`.
  - The owner confirms with `confirm <code>` in their Discord DM, where Discord authenticates the author and the chief can only post as the bot, or with `team-promote confirm <code>` in a terminal.
  - Exact duplicates are marked, not promoted twice.
  - Nothing is deleted.
- **Context and status**:
  - The chief hook gains `morning brief`, `CI failures`, `spend` and `staged facts` sections, read from local state only.
  - `team-status` gains `cost` and `ci` lines.
  - `claude-notify` stays quiet in the relayed session, so a prompt is not DMed twice.

## Non-goals
- No guild channels, no other Discord users and no other channel plugins. No webhook channel into the live session: CI text would then reach a session that holds private data and outbound tools with no human in between.
- No calendar in the unattended brief: `claude setup-token` tokens cannot load claude.ai connectors. No Calendar API client or OAuth secret.
- No Gmail tools for the chief. Gmail stays drafts-only through fix-39's deny rules, which the rendered settings repeat.
- No browser tools, no `Agent` tool and no new write path for the chief beyond feat-46's.
- No change to `team-dispatch`, the label model, `label_actors`, the engineer's tools or the deny rules in `claude/settings.example.json`.
- No semantic dedupe or editing of notes by a model, and no aging of promoted facts.
- No sandboxing of the chief's Bash (a follow-up). No hosted or cloud scheduling.

## Impact
- **Specs.** It adds requirements to `software-team` and `install-sync` and modifies none. That avoids colliding with feat-42 (scheduler), feat-45 and feat-46, which are in flight. Where an added requirement extends one of theirs (the scheduler's unit list, the `knowledge` object), the design names the reconcile step at archive.
- **Guard hooks and deny rules.**
  - It adds the guard hook `team-chief-calendar-guard.sh`.
  - It adds `bin/team-chief`, which renders the chief session's permission rules and the Discord access file, to the `dnw-apply` alert list. `claude/agents/chief.md` is there from feat-46.
  - The deny rules in `claude/settings.example.json` and the existing guard hooks are unchanged.
- **What an agent can do afterwards that it could not before:**
  - The interactive chief can receive the owner's Discord DMs and reply to that DM.
  - It can read the owner's calendar and create events on one agent calendar.
  - It can read Actions runs and issues through a read-only MCP server.
  - Every public or state-changing action in the relayed session asks the owner first. That covers `gh` writes, `gh api`, WebFetch, file edits and calendar create.
  - One headless pass with no tools writes three lines that reach only the owner.
  - No new unattended agent can push, merge, label, comment, send email or edit notes. `team-promote` is a script and promotes only what the owner confirmed or allowlisted.
- **Already-installed machines need more than `dnw-apply`.** The tasks file lists the owner-only steps:
  - Create the Discord app and bot.
  - Install the plugin, Bun and tmux.
  - Put the token in the secret store and set `token_command`.
  - Do a claude.ai `/login`, connect Calendar and create an agent calendar.
  - Install `ccusage` at the pinned version.
  - Trust the chief workdir once.
  - Add the config keys.
  - Run `team-schedule install`.
  - Optionally, install `github-mcp-server` and scan it with Snyk agent-scan.

  Without the new config keys every new feature is off and nothing changes.
- **Installers.** `bin/*`, `claude/hooks/*.sh` and `claude/agents/*.md` are in the managed set through `scripts/install-manifest.sh`, so `install.sh` and `install.ps1` place every new file with no installer edit.
- **Supply chain.**
  - `ccusage` is pinned by exact version.
  - The Discord plugin version is recorded and checked by `team-chief doctor`.
  - `github-mcp-server` is a pinned vendor release binary.
  - New MCP servers are scanned with a pinned `snyk-agent-scan` before use.
  - `@ccusage/mcp` is deprecated and not used.
