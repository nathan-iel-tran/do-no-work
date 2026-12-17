## MODIFIED Requirements

### Requirement: Settings example wiring
`claude/settings.example.json` SHALL wire `autonomy-gate`, `gate-self-merge` and `openspec-autonomy` under `PreToolUse` for `Bash`, `protect-lint-config` under `PreToolUse` for `Edit|Write|MultiEdit`, `autonomy-toggle` under `UserPromptSubmit`, `go-check` under `PostToolUse` for `Write|Edit`, `stop-gate` under `Stop`, and `team-chief-context` under `SessionStart` with matcher `startup|clear|compact`. It SHALL NOT wire `team-context-budget`, which only the dispatcher's per-run settings file wires. It SHALL carry `permissions.deny` entries for `rm`, `sudo`, `git push origin main`, `git push origin master`, `git push --force`, `gh pr merge --admin`, `Edit` of `~/.claude/settings.json`, `~/.claude/settings.local.json` and `~/.claude/autonomy-level`, and the claude.ai Gmail connector tools that send mail (`mcp__claude_ai_Gmail__send_message`, `mcp__claude_ai_Gmail__reply`, `mcp__claude_ai_Gmail__forward`; drafts stay allowed). It SHALL carry `permissions.ask` entries for `Edit` of `~/.claude/hooks/**` and `~/Github/do-no-work/claude/hooks/**`. It SHALL NOT carry a rule Claude Code never enforces: a `Write`, `NotebookEdit`, `MultiEdit`, `Glob` or `Grep` rule with a path (the `Edit` and `Read` rules cover those tools), or a `Bash` rule that mixes `*` with a trailing `:*` or has `:*` before the end. `dnw-doctor` compares a user's settings against this file.

#### Scenario: Doctor against its own example
- **WHEN** a user's settings are a copy of `claude/settings.example.json`
- **THEN** `dnw-doctor` reports no missing hook or deny rule

#### Scenario: Chief hook wired, budget hook not
- **WHEN** a test reads `claude/settings.example.json`
- **THEN** `SessionStart` has an entry with matcher `startup|clear|compact` running `team-chief-context.sh`, and no entry runs `team-context-budget.sh`

#### Scenario: Rules Claude Code ignores
- **WHEN** a test reads the `allow`, `ask` and `deny` lists of `claude/settings.example.json`
- **THEN** none is `Write(<path>)`, `NotebookEdit(<path>)`, `MultiEdit(<path>)`, `Glob(<path>)` or `Grep(<path>)`, and none is a `Bash` rule that mixes `*` with a trailing `:*`

#### Scenario: Mail send denied
- **WHEN** a test reads `permissions.deny` of `claude/settings.example.json`
- **THEN** it holds `mcp__claude_ai_Gmail__send_message`, `mcp__claude_ai_Gmail__reply` and `mcp__claude_ai_Gmail__forward`
