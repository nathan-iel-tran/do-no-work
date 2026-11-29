## 1. Decision log

- [x] 1.1 Failing tests first: line fields and hash, no raw command, `CLAUDE_GUARD_LOG` override, unwritable log keeps the decision and warns once, allow writes nothing, stats counts and window
- [x] 1.2 `guard-log.sh` and `guard_log.py` helpers
- [x] 1.3 Wire every deny/ask path with a short rule id
- [x] 1.4 `bin/dnw-guard-stats` with usage()
- [x] 1.5 Measure the gate hook before and after
- [x] 1.6 `docs/hooks.md`, `docs/scripts.md`, README, changelog fragment, TODO
- [x] 1.7 `./tests/run-all.sh` and `openspec validate --all --strict`
- [x] 1.8 Hardening: logging never changes a decision (any exception, surrogate input, missing helper), no relative log paths, helper loaded only on deny/ask, helper files count as guard files in `dnw-apply`
