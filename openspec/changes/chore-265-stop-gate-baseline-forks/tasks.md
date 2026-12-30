## 1. Tests
- [x] 1.1 `tests/stop_gate_baseline_spawns_test.sh`: steady-state external tools are `jq`, `git`, `cksum` once each; baseline file name and content for a Bash call, a nested new file, an odd session id and a non-repo (spawn assertion red before the change)

## 2. Hook
- [x] 2.1 `claude/hooks/stop-gate.sh`: fewer spawns in the `--baseline` path, same behaviour

## 3. Docs and gates
- [x] 3.1 `changelog.d/chore-265.md`
- [x] 3.2 `openspec validate chore-265-stop-gate-baseline-forks --strict`; `tests/hooks_test.sh`, `tests/research_hooks_test.sh`, `tests/portability_test.sh`, `tests/docs_links_test.sh`, the new suite; `hookdiff.py sg` reports 0 differ
