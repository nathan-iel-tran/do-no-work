## Why
The guard hooks append every deny and ask to `${CLAUDE_GUARD_LOG:-$HOME/.claude/guard-log.jsonl}`, which `dnw-guard-stats` reads to tune noisy rules. `tests/block_secrets_test.sh` and `tests/research_hooks_test.sh` (protect-lint-config cases) ran the hooks with the real HOME and no `CLAUDE_GUARD_LOG`, so every test run wrote fake decisions into the owner's real log. On one machine 598 of 639 entries (94%) were test pollution (empty `cwd_repo`, bursts of 15 per run). That breaks "never point a test at the real home" and makes the stats mostly noise.

## What Changes
- `tests/run-all.sh` exports `CLAUDE_GUARD_LOG` to a file in a temp dir for the whole run, removed by a trap.
- `tests/block_secrets_test.sh` and `tests/research_hooks_test.sh` set their own temp `CLAUDE_GUARD_LOG` so a standalone run is safe too.
- New `tests/test_isolation_test.sh` runs every hook-executing suite with `HOME` at a fresh sentinel directory and `CLAUDE_GUARD_LOG` unset, and fails when `$HOME/.claude/guard-log.jsonl` appears.

## Non-goals
- No hook behaviour change and no change to the log format or location.
- The real log is not edited; dropping the polluted entries is the owner's call.

## Impact
- Touches no guard hook and no deny rule.
- Specs: `agent-guardrails` gains "Guard log isolation in tests".
- Code: `tests/run-all.sh`, `tests/block_secrets_test.sh`, `tests/research_hooks_test.sh`, `tests/test_isolation_test.sh`, `docs/operations.md`, `changelog.d/fix-20.md`, `TODO.md`.
