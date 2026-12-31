## Why
- `stop-gate.sh --baseline` is wired under PreToolUse for `Bash|Write|Edit|MultiEdit|NotebookEdit|mcp__.*`, so it runs on about 55,000 tool calls a day.
- In the steady state, when the baseline file already exists, the call still spawns `cut` and `tr` and, when `XDG_RUNTIME_DIR` is unset, `id`, none of which change the outcome.

## What Changes
- `claude/hooks/stop-gate.sh`, three cuts, nothing else:
  - `baseline_path` trims the `cksum` output with `${sum%% *}` instead of piping it through `cut`.
  - A session id made only of `A-Za-z0-9_-` gets its `_` suffix in bash; any other id goes through the same `tr` as before.
  - `ACC` (the only user of `id -u`) is set after the `--baseline` step, which exits before using it.
- `INPUT=$(cat)` and every `dirname` call stay as they are.
- `tests/stop_gate_spawns_test.sh` (new) pins the external tools a steady-state call runs and the baseline file names and content.

## Non-goals
- No change to how input is read, how paths are walked, the `jq` filter or the Stop path.

## Impact
- `claude/hooks/stop-gate.sh` (guard hook path), the new test, a changelog fragment. No spec requirement changes.
