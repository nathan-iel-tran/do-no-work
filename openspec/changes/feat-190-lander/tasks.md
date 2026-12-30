## 1. Lander
Files: `tests/team_lander_test.sh`, `bin/team-lander`.
- [x] 1.1 Test first, `tests/team_lander_test.sh` over the real `land.sh` and one fake `gh`: READY merges pinned with label and merge as separate calls; NEEDS-REVIEW, NEEDS-OWNER, VETO-WAIT, HOLD-WAIT, red and pending skip; head moved between check and merge is refused; forged verdict in the PR body is ignored; each gh failure fails closed; team-mechanic branch skipped; status evidence (valid, unlisted creator, other head, not success); stale label; own-login PR; token file checks; scope (topic, repos, archived, engine repo, failed owner search)
- [x] 1.2 `bin/team-lander`: policy file, token, scope, one-PR flow, `--dry-run`, `--covers <repo>`

## 2. Engine
Files: `tests/team_lander_gate_test.sh`, `bin/team-dispatch`.
- [x] 2.1 Test first, `tests/team_lander_gate_test.sh`: plan-limit 403 with a covering lander dispatches, with a refusing or missing lander skips as before, readable and incomplete protection still fails
- [x] 2.2 `protection_read` asks `team-lander --covers` at the two plan-limit answers

## 3. Units and docs
- [x] 3.1 `examples/team/lander.json`, `examples/team/systemd/dnw-team-lander.{service,timer}`
- [x] 3.2 README owner-action section, `docs/team.md`, `docs/scripts.md`, `docs/config.md`, `docs/REFERENCE.md`
- [x] 3.3 `changelog.d/feat-190.md`
- [x] 3.4 `openspec validate feat-190-lander --strict`, `openspec validate --all --strict`, targeted suites, `pr-size local`
