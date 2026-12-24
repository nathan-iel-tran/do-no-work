## 1. Tests first
- [x] 1.1 `tests/team_librarian_test.sh`: fake `gh` filters by merge time; window, late-merged PR, backfill of a failed night, watermark on every outcome, cap, author allowlist, timeout, record fields
- [x] 1.2 `tests/team_lib_test.sh`: `team_now`, `team_bounded` (with and without `timeout`), `librarian_timeout_seconds` default and validation

## 2. Code
- [x] 2.1 `bin/team-lib.sh`: `team_now`, `team_bounded`, `librarian_timeout_seconds` default and check
- [x] 2.2 `bin/team-security`, `bin/team-mechanic`: `bounded` delegates to `team_bounded` (`tests/team_mechanic_test.sh` gives its no-`timeout` PATH `dirname` so `team-lib.sh` still loads)
- [x] 2.3 `bin/team-librarian`: window and watermark, cap, `--date` as a UTC day, author allowlist, agent timeout, page size 1000, record and prompt

## 3. Docs and records
- [x] 3.1 `docs/scripts.md`, `docs/team.md`, `docs/config.md`, `examples/team/config.json`
- [x] 3.2 Changelog fragment `changelog.d/fix-63.md`
- [x] 3.3 `openspec validate fix-63-librarian-window --strict` and `openspec validate --all --strict`
