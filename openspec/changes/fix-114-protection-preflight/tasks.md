## 1. Preflight
- [x] 1.1 Test first in `tests/team_dispatch_preflight_test.sh`: plan-limit 403 leaves the issue ready, no claim, no run record, skip line names the cause; dry run reports the same skip; protected and unprotected repos behave as before
- [x] 1.2 `protection_read` words the plan-limit 403 plainly; `consider()` runs a once-per-repo preflight before the claim

## 2. Docs
- [x] 2.1 `docs/team.md`
- [x] 2.2 `changelog.d/fix-114.md`
