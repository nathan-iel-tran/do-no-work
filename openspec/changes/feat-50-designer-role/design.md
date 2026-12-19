## Approach
Roles are data. The dispatcher resolves one role per run, and everything else in the run (worktree, fence, settings, deny list, result protocol) is unchanged.

## Registry
`roles.<name>` is `{"agent": "<file name in claude/agents without .md>", "label": "role:<name>", "allowed_tools": [..], "mcp_servers": {<name>: <server json>}, "proof": "screenshots" | null}`. Only `agent` and `label` are required. `allowed_tools` defaults to `eng_allowed_tools`, then to the built-in default list. `eng` is not a key; naming it is an error. `team_config_load` checks structure and forbidden grants with jq, then that `$TEAM_AGENTS_DIR/<agent>.md` exists (default `~/.claude/agents`, where `claude --agent` looks). The dispatcher repeats the forbidden-grant check against its own `DENY_RULES` before it does anything.

A grant is forbidden when it is bare `Bash`, `Bash(*)`, or a Bash rule whose command is the same as or narrower than a deny rule's command, or is `gh`, `gh:*`. Broader grants such as `Bash(git:*)` stay legal because the per-run deny list always wins over an allow rule.

## Resolving the role
After a claim the dispatcher holds the issue's labels. For each `role:*` label it finds the actor of the latest `labeled` event for that name from the events API (one call). A label whose actor is not in `label_actors`, or has no event, is ignored and logged, as `ready` is. Of the trusted ones: none means `eng`; two or more means blocked (`two role labels`); one that is not a configured role means blocked (`unknown role`). Blocked goes through `conclude`, which adds `needs-human` and removes `claimed:eng` and comments. The role name is written to the run record (`role`), and resumes read it from there, so a label change after the claim does not change a running issue's role.

## Launch
`role_setup` fills the agent name, the tool string and extra arguments. With `mcp_servers` it writes `$TEAM_STATE_DIR/runs/<key>.mcp.json` as `{"mcpServers": ...}` and adds `--mcp-config <file> --strict-mcp-config`. The `eng` role adds neither. `DNW_TEAM_ROLE` stays `eng` for every role so the context-budget hook and tool guards that key on it keep working; the agent name is what differs.

## Skills and plugins in a headless run
`claude -p` loads user-level skills (`~/.claude/skills`), user plugins enabled in `~/.claude/settings.json` and the user's MCP config exactly as an interactive session does; the dispatcher's `--settings <file>` is merged on top, not instead. So the owner installs `impeccable`, the Emil Kowalski skills and `ui-ux-pro-max` at user level on the host, and `--strict-mcp-config` with the role's `--mcp-config` restricts MCP to the role's servers only. The agent file lists `Skill` and the chrome-devtools server in `tools:` and the example role lists them in `allowed_tools`, because `dontAsk` denies anything not allowed.

## Proof gate
`proof_gate` runs in `finalize_pr` after the lessons check for a role with `proof: "screenshots"`. It renders the PR body with `gh api markdown` (GitHub's own renderer, so code, comments, titles and escapes are already resolved) and requires an `<img>` with an absolute http(s) `src` inside the tag between the `Proof` `<h2>` and the next `<h1>` or `<h2>`. Otherwise the run is `blocked` with `proof has no screenshot` and the issue gets `needs-human`. A failed render is `blocked` with `could not render the PR body to check proof`; the next tick retries, with no local fallback parser.
