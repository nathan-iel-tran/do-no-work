## Why
Claude Code prints a warning at start for every `Write(path)` rule in the owner's settings: path rules for `Write` are accepted but never matched, so only `Edit(path)` rules apply (Edit rules cover every file-editing tool). The example's `Write(~/.claude/autonomy-level)`, `Write(~/.claude/hooks/**)` and `Write(~/Github/do-no-work/claude/hooks/**)` look like guards and guard nothing. A `Bash` rule that mixes `*` with a trailing `:*` has the same problem (matched as a literal prefix, never matches). Separately, nothing denies sending mail through the claude.ai Gmail connector, though the rule is that a human sends every email.

## What Changes
- Remove the three `Write(...)` rules from `claude/settings.example.json`; their `Edit(...)` twins already carry the guard.
- Add `mcp__claude_ai_Gmail__send_message`, `mcp__claude_ai_Gmail__reply` and `mcp__claude_ai_Gmail__forward` to `permissions.deny`. Drafts stay allowed.
- `tests/hooks_test.sh` fails on any `Write`, `NotebookEdit`, `MultiEdit`, `Glob` or `Grep` rule with a path, on any `Bash` rule that mixes `*` with a trailing `:*` or has `:*` mid-pattern, and on a missing Gmail send deny.
- `docs/config.md` states the rule syntax the example relies on.

## Non-goals
- No change to the user's own settings; `dnw-doctor` already warns on a missing deny rule, so it now warns about the three Gmail rules.
- No deny for Google Drive sharing or Calendar invites.

## Impact
- Guard contract file: `dnw-apply` alerts the owner on the change.
- Specs: `agent-guardrails` "Settings example wiring" modified (it also named Write rules and listed the hook paths as deny; they are `ask`).
- Code: `claude/settings.example.json`, `tests/hooks_test.sh`, `docs/config.md`, `changelog.d/fix-39.md`.
