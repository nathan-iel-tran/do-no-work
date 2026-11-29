## 1. Edit accumulator and edited-file check

- [x] 1.1 Failing tests first: accumulator records and dedups per session; stop blocks on a new tsc error and a new ruff finding; ignores pre-existing and unedited-file findings; skips with a note when a tool is missing; clears after a clean stop
- [x] 1.2 `edit-accumulator.sh` and `stop-typecheck.sh`; `stop-gate.sh` calls the check and clears the accumulator
- [x] 1.3 Settings example wiring, `docs/hooks.md`, `docs/REFERENCE.md`, README and changelog fragment
- [x] 1.4 `./tests/run-all.sh`, shellcheck and `openspec validate --all --strict`
- [x] 1.5 Hardening after review: tsbuildinfo to temp, tsc crash reporting, process-group timeout and Stop timeout, per-repo accumulator drop, anchored path matching, per-user accumulator dir, loop-breaker test, TODO.md
