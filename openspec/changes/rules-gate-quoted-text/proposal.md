## Why

The `block-pass-noninteractive` rule treats a backtick as a command boundary, so quoted prose such as a markdown code span in a heredoc body or a commit message was denied as if it ran `pass`.

## What Changes

- `rules-gate` normalises Bash command text before matching: quoted-tag heredoc bodies are removed (unquoted-tag bodies expand substitutions and are kept) and backtick spans inside quotes are removed. Real command substitution outside quotes is still matched.

## Impact

- Spec: `agent-guardrails` (Rules gate).
- Code: `claude/hooks/rules_gate.py`.
- Tests: `tests/rules_gate_test.sh`.
