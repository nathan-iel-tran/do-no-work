## 1. Scope flag
Files: `tests/team_status_scope_json_test.sh`, `bin/team-lib.sh`, `bin/team-status`.
- [x] 1.1 Tests: listing, archived dropped, one search per owner, truncation, other failure, unset topic, combination refused, no writes
- [x] 1.2 Record truncated owners in the library; implement `--scope-json`

## 2. Schedule next
Files: `tests/team_schedule_next_test.sh`, `bin/team-schedule`.
- [x] 2.1 Tests: systemd, launchd, cron, nothing installed, extra argument, read-only
- [x] 2.2 Implement `next`

## 3. Docs
- [x] 3.1 `docs/team.md`, `docs/scripts.md`, `README.md` if needed, changelog fragment, TODO, PLAN
- [x] 3.2 `openspec validate --all --strict`, shellcheck, targeted suites, `pr-size local`
