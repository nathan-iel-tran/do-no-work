## 1. Tests
- [x] 1.1 `tests/stop_gate_spawns_test.sh`: no `cut`, no `tr` for a plain session id, no `id` in `--baseline`; `tr` still runs for an odd id; `id` still runs on the Stop path; baseline names and content unchanged (red before the hook change)

## 2. Hook
- [x] 2.1 `claude/hooks/stop-gate.sh`: the three cuts

## 3. Docs and gates
- [x] 3.1 `changelog.d/chore-265.md`
- [x] 3.2 `openspec validate chore-265-stop-gate-spawns --strict`; `tests/hooks_test.sh`, `tests/portability_test.sh`, `tests/docs_links_test.sh`, the new suite; `compare.py` reports 0 differ
