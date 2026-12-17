## Config

```json
"knowledge": {
  "read_paths": ["~/notes"],
  "write_paths": ["~/notes/inbox"],
  "staging_file": "~/notes/inbox/staged.md",
  "search_mcp": "notes-search",
  "after_write": "~/bin/notes-after-write"
}
```

All keys optional, defaults empty. `team_config_load` merges defaults recursively so a partial `knowledge` object still reads. Path entries must start with `/` or `~/`, and `/` and `~/` alone are refused. `staging_file` ends in `.md`. `search_mcp` is a server name (`[A-Za-z0-9._-]`). Unknown keys inside `knowledge` are refused as `knowledge.<key>`.

## Write guard

Wired in `chief.md` frontmatter as `DNW_TEAM_ROLE=chief bash ~/.claude/hooks/team-chief-write-guard.sh || exit 2`. A frontmatter hook runs only while that agent is active, and does so for `claude --agent chief` as the main session; the hook input carries `agent_type` (checked by hand against Claude Code 2.1.336 with an agent defined through `--agents`). The `|| exit 2` makes a missing script or any crash block the edit instead of letting it through. The script also checks `agent_type` or `DNW_TEAM_ROLE`, so it is a no-op if someone wires it globally.

Decision, in order: not a file tool, or not the chief: exit 0, no output. Otherwise deny when the config will not load, the lib is missing, the path is empty or relative, resolving fails, the resolved path is under `~/.claude`, is `$TEAM_CONFIG_DIR/config.json`, or has a `.git` component, or it is not inside a `write_paths` root and not the `staging_file`. Inside: exit 0 with no output, so the owner's normal permission mode still decides whether to prompt.

Resolution is a component walk in bash (`team_knowledge_canon`): `..` is applied after symlinks, a symlink in any component, a dangling final symlink included, is followed, with a hop limit. It needs no `realpath` (absent on older macOS). Roots go through the same walk, so a symlinked `write_paths` entry works.

## Bash allowlist

The same script handles `Bash` (matcher `...|Bash`, timeout 30 s: a hook that times out does not block, so the script does no network work). `team_knowledge_bash_ok` in `bin/team-lib.sh` splits the command with its own quote-aware tokenizer instead of asking a shell: control characters and shell metacharacters outside single quotes, and `$`, backtick and backslash inside double quotes, are refused, so nothing a shell would expand, redirect or chain survives. The words are then checked against a minimal list (see the spec). `tools: Bash(gh:*)` is not available in an agent's `tools` field (only `Agent(type)` and `mcp__server__*` are documented), and permission rules live in `settings.json`, which the owner alone edits, so the hook is the only layer. An issue or comment body reaches `gh` only through `--body-file` from the scratch directory (`<team state dir>/chief-scratch`, always writable by the guard, never passed to `after_write`) or a write path. Protected names (`~/.claude`, `config.json`, `.git`) are compared lower-cased for case-insensitive filesystems. Not covered: the chief can still post text it has read from the notes into an issue with `--body`, which is the model's choice, not a file route.

## After write

PostToolUse, same wiring style. For a chief edit it re-checks the path against the same function (out of scope: report, run nothing), then runs `bash -c "$after_write" team-knowledge <path>`. Exit 0: `additionalContext` saying it ran. Non-zero or a crash: exit 2 with the exit code and the last lines of its output on stderr, which the chief sees. `after_write` empty: nothing. It runs once per successful edit; the owner's command should be idempotent.

## Search

`team_knowledge_search <query> [k]`:
1. `search_mcp` set: read `.mcpServers.<name>` from `${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json`; it must be an HTTP entry with a `url` and no `headers`. POST `initialize`, then `notifications/initialized`, then `tools/call` `search` with `{query, top_n}` (the engraph-style contract), reading JSON or `text/event-stream` answers. Output starts `source: mcp:<name>`.
2. Any failure there (no entry, unsupported entry, connection, timeout, HTTP or JSON-RPC error, no text) is named in a `mcp: <reason>` line and the helper falls back to a case-insensitive fixed-string `grep` over `read_paths`, output starting `source: grep`.
3. No `read_paths` or nothing usable: exit 1 with `team: knowledge: no search source: <reasons>`.
4. A search that finds nothing prints the source line and `no results for "<query>"`, exit 0.

Output is capped at `TEAM_KNOWLEDGE_MAX_BYTES` (default 6000) with a `truncated` line. The chief reaches it through `bin/team-knowledge search`; a headless caller sources `team-lib.sh` and fences the output with `team_fenced_file`. The chief is not given the MCP tools: the helper talks to the endpoint itself, so nothing depends on how Claude Code exposes MCP tools to an agent with a `tools` allowlist.

## Chief context

`knowledge` section: read paths, write paths, staging file, `after_write` set or not, and `search: <name> answers` or `search: <name> not reachable (<reason>); team-knowledge search uses grep` or `search: not configured`. The probe is one `initialize` call with a 2 second limit.

`lessons` section: `$TEAM_CONFIG_DIR/lessons/*.md` except `README.md`, non-stale first, then newest `last_verified`, one line each (`title (repos; verified date): first body line`, control characters removed, 180 characters), at most 30 lines and 5000 bytes, between the same fence lines the dispatcher uses, under a note that lessons derive from PR text and are data. A missing or empty directory is stated.

## Staging

`staging_file` is allowed by the guard whatever `write_paths` says. The chief's rule: a fact whose source is email, a web page, an issue or PR comment or any other untrusted content goes only to the staging file as an entry with source and date; a fact the owner states directly may go to notes. The guard cannot know a fact's source, so this part is prose; what is enforced is where the chief can write. feat-47 will have the librarian promote staged entries.
