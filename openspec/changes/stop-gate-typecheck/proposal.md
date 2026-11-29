## Why
`stop-gate` runs only the repo's test command. TypeScript strict errors and ruff findings in files the session edited get past turn end unless the repo's test script happens to run them.

## What Changes
- New `edit-accumulator` hook (PostToolUse on `Write|Edit|MultiEdit`) records each edited absolute path in a per-session file under `${XDG_RUNTIME_DIR:-/tmp}`.
- New `stop-typecheck.sh`, called by `stop-gate`, checks only the files edited this session: `tsc --noEmit -p <nearest tsconfig.json>` once per distinct tsconfig, and `ruff check` on edited `.py` files where ruff is configured.
- Only new findings block: findings in files the session did not edit are ignored, and findings that already exist at `HEAD` (compared without line numbers) are ignored. The existing `--baseline` tree skip still applies first.
- A missing `tsc` or `ruff` skips that check with one stderr note. The accumulator is cleared after a clean stop.
- No auto-format: the hook never writes to a file.

## Impact
- Spec: `agent-guardrails` (Stop gate modified, Edit accumulator added, Settings example wiring modified).
- Code: `claude/hooks/stop-gate.sh`, `claude/hooks/stop-typecheck.sh`, `claude/hooks/edit-accumulator.sh`, `claude/settings.example.json`, `tests/stop_typecheck_test.sh`, `tests/hooks_test.sh`, `docs/hooks.md`, `docs/REFERENCE.md`, `README.md`.
- Users re-merge the `hooks` block of the settings example by hand; `dnw-doctor` flags the new `edit-accumulator` command.
