## Why
`claude-notify` DMs are plain text (`[WSL] Approval needed - owner/Github (1f29474f)`), hard to scan on a phone, and show a two-level path that hides which worktree needs you. The owner's other bots use Discord-native markdown headers.

## What Changes
- Approval DMs: `### 🔐 Approval needed · <dir>`, a muted `-# <host> · <session tag> · <tool>` line, and the redacted, truncated detail in a code block. Backticks in the detail are replaced so it cannot close the block.
- Idle and other notifications: `### ⏳ Waiting for you · <dir>` (default body dropped) and `### 🔔 <type> · <dir>`.
- `<dir>` is the last path component of the cwd.

## Non-goals
- No change to redaction, truncation limits, dedupe, async send or `--message`.

## Impact
- Touches no guard hook and no deny rule. Specs: `agent-guardrails` gains a "Notification format" requirement (the hook had none beyond `--message`).
- Code: `claude/hooks/claude-notify.sh`, `tests/claude_notify_test.sh`, `docs/hooks.md`, `changelog.d/feat-28.md`.
