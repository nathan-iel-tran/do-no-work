## Why
`stop-gate.sh --baseline` runs on every Bash, Edit, Write, MultiEdit, NotebookEdit and MCP call. It started `jq` four times per call (cwd, stop_hook_active, session_id, file_path), about 40-50 ms of which 15-20 ms is the three extra `jq` starts. Over 19-25 Dec that was about 2,300 calls a day, the second largest hook CPU cost after `rules-gate`.

## What Changes
- In `--baseline` mode the hook reads session id, cwd and file path with one `jq -j` call that emits them NUL-separated, read with `IFS= read -r -d ''`, so newlines, tabs, padding and unicode inside a field cannot shift the others. It skips `stop_hook_active`, which baseline mode never reads.
- Each field gets the value the old per-field `jq -r` gave: the session id goes through the same `printf '%s\n' | tr -c 'A-Za-z0-9_-' '_'` (a NUL becomes `_`, as `tr` did), and cwd and file path lose trailing newlines and NUL bytes as `$(...)` did.
- Input outside the plain shape (not exactly one JSON object, or a non-string session id, cwd or file path, or a non-object `tool_input`) falls back to the old four-`jq` reads, unchanged.
- The Stop path is unchanged.

## Impact
- Specs: `agent-guardrails` (the baseline call is now a stated requirement).
- Code: `claude/hooks/stop-gate.sh`, `tests/research_hooks_test.sh`, `changelog.d/fix-81.md`.
- Hook path: owner merge.
