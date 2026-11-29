## 1. Tests first
- [x] 1.1 `tests/rules_gate_test.sh`: each seed rule fails on its real past instance, passes on near misses
- [x] 1.2 `tests/rules_gate_test.sh`: block vs warn output, file events with `path`, disabled rule, deterministic order
- [x] 1.3 `tests/rules_gate_test.sh`: invalid, oversized, catastrophic-regex and unsupported-event rules are skipped with one stderr warning and the rest still run
- [x] 1.4 `tests/rules_gate_test.sh`: timing, no rules dir, no match
- [x] 1.5 `tests/install_test.sh`: rules.d installed alongside hooks
## 2. Code
- [x] 2.1 `claude/hooks/rules-gate.sh` and `claude/hooks/rules_gate.py`
- [x] 2.2 `claude/rules.d/*.md` seed rules; `scripts/install-manifest.sh` places them
- [x] 2.3 `claude/settings.example.json` entry
- [x] 2.4 `claude/skills/hookify/SKILL.md`
## 3. Hardening after review
- [x] 3.0 Bad rules (overflow, recursion, FIFO, block scalar), malformed payloads, newline and wrapper prefixes, all stash and sed forms, truncation head and tail, no-setitimer platforms, BOM and CRLF, 100-rule cap and time budget each have a failing-first test
## 4. Docs
- [x] 4.1 `docs/hooks.md`, `docs/skills.md`, `docs/REFERENCE.md`, `docs/config.md`, README
- [x] 4.2 `changelog.d/feat-25.md`, `TODO.md` follow-ups (prompt and stop events, conditions)
- [x] 4.3 `./tests/run-all.sh` and `openspec validate hookify-rules --strict`
