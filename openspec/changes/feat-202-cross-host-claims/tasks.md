## 1. Tests first
- [ ] 1.1 Write `tests/team_claims_test.sh` (two fake hosts, one shared fake `gh`): both orders, loser withdraws, stale takeover, old host wakes, crash after posting, renewal, API failure at each step, forged claim, malformed claim, several pages, feature off identical calls. Show it failing.

## 2. Code
- [ ] 2.1 `bin/team-lib.sh`: `cross_host_claims` and `claim_stale_minutes` in the defaults and checks.
- [ ] 2.2 `bin/team-dispatch`: host id, take, renew, lose, release, and the call sites.

## 3. Docs
- [ ] 3.1 `docs/team.md` (replace the two-host warning), `docs/config.md`, `docs/REFERENCE.md`, `examples/team/config.json`, `changelog.d/feat-202.md`.

## 4. Gate
- [ ] 4.1 Targeted suites, `portability_test.sh`, `public-safety-check.sh`, `changelog.sh check`, `openspec validate --all --strict`, `pr-size local`.
