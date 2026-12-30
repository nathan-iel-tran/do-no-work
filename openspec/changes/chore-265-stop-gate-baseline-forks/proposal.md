## Why
- `stop-gate.sh --baseline` is wired under PreToolUse for `Bash|Write|Edit|MultiEdit|NotebookEdit|mcp__.*`, so it runs on about 55,000 tool calls a day (41,443 Bash, 7,930 Edit and 3,774 Write in the last 24 h of transcripts, plus MCP calls).
- In the steady state, when the baseline file for the session and repo already exists, it does nothing but still spawns `cat`, `tr`, `dirname`, `git`, `cksum`, `cut` and `jq`, plus `id` when `XDG_RUNTIME_DIR` is unset and a handful of subshells. Interleaved, n=60, min of runs: 26.7 ms against 14.7 ms for a script doing only the needed work.

## What Changes
- `claude/hooks/stop-gate.sh`, `--baseline` path only: stdin is read with the `read` builtin (a `cat` only for inputs over 8192 characters or holding a NUL byte), the session id is sanitised with a bash pattern in the C locale, the parent directory walk is done in bash, the checksum suffix is cut with parameter expansion, `jq` reads the input from a here-string, and `id -u` for the accumulator path is evaluated after the baseline step, which never uses it. The steady state runs `jq`, `git` and `cksum` once each.
- The baseline file name (`claude-stop-gate-<session>.base.<cksum of root>`), its content and the fallback to the full parse on odd input are unchanged. The Stop path reads its input and parses it as before.
- `tests/stop_gate_baseline_spawns_test.sh` (new) pins the external tools a steady-state call runs, using counting shims on `PATH`, and the baseline file name and content for several inputs.

## Non-goals
- No change to the `jq` filter, the Stop path, or what any input does.

## Impact
- `claude/hooks/stop-gate.sh` (guard hook path: veto tier), the new test, a changelog fragment. No spec requirement changes.
