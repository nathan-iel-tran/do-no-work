## 1. Tests first

- [ ] 1.1 `tests/fixtures/team-app/`: a fake `curl` for the two GitHub App endpoints (verifies the JWT signature against a test public key, records every request, answers from per-test switches) and a helper that adds a test key, the two fake commands and their config keys to a suite's fixture
- [ ] 1.2 `tests/team_app_token_test.sh`: scoped request and verified JWT, token and `GH_CONFIG_DIR` in the run's environment, dispatcher `GH_TOKEN` replaced, resume mints again, App not configured (default commands, failing command, bad key, timeout), not installed, wider answer, HTTP 401, no secret in any log, record, settings, comment or argument
- [ ] 1.3 `tests/team_eng_sandbox_test.sh`: `~/.config/gh` is no longer in `allowRead`, is under `denyRead`, and has a Read deny rule
- [ ] 1.4 `tests/team_lib_test.sh`: the two config keys validate and default
- [ ] 1.5 The other dispatcher suites (`team_dispatch_fixture.sh`, `team_checks_fixture.sh`, `team_roles_test.sh`, `team_chief_answer_test.sh`) configure the App so their engineers still start

## 2. Code

- [ ] 2.1 `bin/team-lib.sh`: `eng_app_id_command` and `eng_app_key_command` defaults and checks; `team_app_token`
- [ ] 2.2 `bin/team-dispatch`: drop `~/.config/gh` from `ENG_ALLOW_READ`; `eng_app_token` in `launch` before the worktree; token, `GITHUB_TOKEN` and `GH_CONFIG_DIR` in `spawn_run`

## 3. Docs

- [ ] 3.1 `docs/team.md` (environment, sandbox, a "Engineer token" section with the owner setup), `docs/config.md`, `docs/scripts.md`, `examples/team/config.json`
- [ ] 3.2 `changelog.d/fix-64.md`
- [ ] 3.3 `openspec validate fix-64-engineer-app-token --strict`, `openspec validate --all --strict`
