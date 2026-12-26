## 1. Tests first
- [x] 1.1 `tests/team_librarian_test.sh`: a refused night leaves the config repo clean
- [x] 1.2 `tests/team_app_token_test.sh`: `GIT_CONFIG_COUNT=08` and a helper-present check
- [x] 1.3 `tests/doctor_test.sh`: `openssl` and `curl` missing from PATH warn
## 2. Code
- [x] 2.1 `bin/team-librarian`: refused nights call `agent_fail`, reset covers the config repo
- [x] 2.2 `bin/team-dispatch`: decimal `GIT_CONFIG_COUNT`
- [x] 2.3 `bin/dnw-doctor`: tool list
## 3. Docs and tests hygiene
- [x] 3.1 `docs/team.md`, `docs/scripts.md`, feat-48 spec prose
- [x] 3.2 `tests/team_gate_bwrap_test.sh`, `tests/team_gate_sandbox_test.sh`
- [x] 3.3 `changelog.d/fix-99.md`
