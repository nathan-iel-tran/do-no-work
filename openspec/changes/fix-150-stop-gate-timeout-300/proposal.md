## Why
team-watch's page suite (`npm test`, 440 Playwright tests) takes about 197 s on WSL, so the stop gate's 120 s default times out with exit 124 on a passing suite. Every turn ends in a false block that gets retried.

## What
- `claude/hooks/stop-gate.sh`: the default of `CLAUDE_STOP_GATE_TIMEOUT` goes from 120 to 300 seconds. The variable still overrides it.
- `docs/hooks.md` states 300 and no longer claims the example Stop hook timeout covers both limits.

## Impact
- Code: `claude/hooks/stop-gate.sh`, `tests/stop_gate_timeout_test.sh`.
- Spec: `agent-guardrails` "Stop gate".
- Risk: a slow repo waits up to 5 minutes at turn end instead of 2. Nothing is checked less; a longer limit cannot skip the gate, it only waits longer.
