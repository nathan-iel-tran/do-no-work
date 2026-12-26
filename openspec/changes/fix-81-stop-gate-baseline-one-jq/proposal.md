## Why
`stop-gate.sh --baseline` runs on every Bash, Edit, Write, MultiEdit, NotebookEdit and MCP call. It started `jq` four times per call (cwd, stop_hook_active, session_id, file_path), about 40-50 ms of which 15-20 ms is the three extra `jq` starts. Over 19-25 Dec that was about 2,300 calls a day, the second largest hook CPU cost after `rules-gate`.

## What Changes
- In `--baseline` mode the hook reads session id, cwd and file path with one `jq` call (the pattern `edit-accumulator.sh` already uses) and skips `stop_hook_active`, which baseline mode never reads.
- The session id is sanitised the same way as before (`printf '%s\n' | tr -c 'A-Za-z0-9_-' '_'`), so the baseline file name the Stop call looks up is unchanged.
- The Stop path is unchanged.

## Impact
- Specs: `agent-guardrails` (the baseline call is now a stated requirement).
- Code: `claude/hooks/stop-gate.sh`, `tests/research_hooks_test.sh`, `changelog.d/fix-81.md`.
- Hook path: owner merge.
