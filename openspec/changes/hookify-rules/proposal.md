## Why

Turning a correction into an enforced rule costs a new shell script, a settings entry, a test file and a doc section. So most corrections stay prose in CLAUDE.md, where they are forgotten. The rule "every correction becomes a lint rule or a check" needs a path that costs one markdown file.

## What Changes

- New `rules-gate` hook (PreToolUse: `Bash|Edit|Write|MultiEdit`) that reads versioned rule files from `claude/rules.d/*.md` (installed to `~/.claude/rules.d/`) and matches them against the command or the new file content.
- The rule format follows the official Anthropic hookify plugin (`name`, `enabled`, `event`, `pattern`, `action`, message body, Python regex) so rules stay portable. Added: `path` glob for file events, `message` in frontmatter. Not supported in v1: `conditions`, events `prompt` and `stop` (a rule with those events is skipped with a warning).
- Protections copied from ECC's hookify runtime: a pattern length cap, a rule size cap, a rule count cap, a per-regex timeout, skip-and-warn on an invalid rule, deterministic (sorted) order.
- Seed rules from past corrections: `pass` run non-interactively (block), `git stash` (warn), GNU-only `sed -i` (warn).
- `hookify` skill (`disable-model-invocation`) that writes a rule file and a test case from a correction.

## Impact

- Spec: `agent-guardrails` (Rules gate).
- Code: `claude/hooks/rules-gate.sh`, `claude/hooks/rules_gate.py`, `claude/rules.d/`, `scripts/install-manifest.sh`, `claude/settings.example.json`, `claude/skills/hookify/SKILL.md`.
- Tests: `tests/rules_gate_test.sh`, `tests/install_test.sh`, `tests/hooks_test.sh`.
- Docs: `docs/hooks.md`, `docs/skills.md`, `docs/REFERENCE.md`, `docs/config.md`, README, `TODO.md`.
