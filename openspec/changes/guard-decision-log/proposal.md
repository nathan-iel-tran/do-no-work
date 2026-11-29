## Why

The guard hooks answer `deny` or `ask` with no record, so there is no way to see which guards fire most and which prompts are noise. The lenient-guard rule says a prompt on a harmless command is a guard bug, and finding those needs data.

## What Changes

- A shared helper (`guard-log.sh` for the shell hooks, `guard_log.py` for the Python gate) appends one JSONL line per `deny` or `ask` to `${CLAUDE_GUARD_LOG:-$HOME/.claude/guard-log.jsonl}`: `ts`, `hook`, `rule`, `decision`, `cmd_sha` (first 12 hex of the SHA-256 of the command) and `cwd_repo` (basename of the cwd). The raw command is never written.
- Every deny/ask exit path calls it: autonomy-gate, gate-self-merge, block-secrets, worktree-guard, protect-lint-config.
- A failed log write reports once on stderr and never changes the decision or exit code.
- New `bin/dnw-guard-stats [-d DAYS]` prints counts per hook, rule and decision for the last N days (default 7), highest first.

## Impact

- Spec: `agent-guardrails` (Guard decision log).
- Code: `claude/hooks/guard-log.sh`, `claude/hooks/guard_log.py`, the hooks above, `bin/dnw-guard-stats`, tests, `docs/hooks.md`, `docs/scripts.md`, `docs/REFERENCE.md`, `README.md`, `TODO.md`.
