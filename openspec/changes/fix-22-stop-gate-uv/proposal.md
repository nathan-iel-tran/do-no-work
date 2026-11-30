## Why
The stop gate auto-detects pytest repos and runs `python3 -m pytest`. uv projects keep pytest in `.venv`, not in the system interpreter, so every turn that ends with edits in a uv repo is blocked with "No module named pytest", whatever the code state.

## What Changes
- Auto-detect picks `uv run --frozen pytest -q -x` when the repo has `uv.lock`, pytest in `pyproject.toml`, and `uv` on PATH. Otherwise it keeps `python3 -m pytest -q -x`.

## Non-goals
- No change to the go, npm, or openspec parts, the owner trust check, or `CLAUDE_STOP_GATE_CMD` / `.claude/stop-gate` overrides.
- No poetry/pdm detection.

## Impact
- Touches no guard hook in the contract set and no deny rule.
- Specs: `agent-guardrails` "Stop gate" modified.
- Code: `claude/hooks/stop-gate.sh`, `tests/stop_typecheck_test.sh`, `docs/hooks.md`, `changelog.d/fix-22.md`.
