## MODIFIED Requirements

### Requirement: Settings example wiring
`claude/settings.example.json` SHALL wire `autonomy-gate`, `gate-self-merge` and `openspec-autonomy` under `PreToolUse` for `Bash`, `protect-lint-config` under `PreToolUse` for `Edit|Write|MultiEdit`, `autonomy-toggle` under `UserPromptSubmit`, `go-check` under `PostToolUse` for `Write|Edit`, `stop-gate` under `Stop`, and `team-chief-context` under `SessionStart` with matcher `startup|clear|compact`. It SHALL NOT wire `team-context-budget`, which only the dispatcher's per-run settings file wires. It SHALL carry `permissions.deny` entries for `rm`, `sudo`, `git push origin main`, `git push origin master`, `git push --force`, `gh pr merge --admin`, `Edit` of `~/.claude/settings.json` and `~/.claude/settings.local.json`, and `Edit` and `Write` of `~/.claude/autonomy-level`, `~/.claude/hooks/**` and `~/Github/do-no-work/claude/hooks/**`. `dnw-doctor` compares a user's settings against this file.

#### Scenario: Doctor against its own example
- **WHEN** a user's settings are a copy of `claude/settings.example.json`
- **THEN** `dnw-doctor` reports no missing hook or deny rule

#### Scenario: Chief hook wired, budget hook not
- **WHEN** a test reads `claude/settings.example.json`
- **THEN** `SessionStart` has an entry with matcher `startup|clear|compact` running `team-chief-context.sh`, and no entry runs `team-context-budget.sh`
