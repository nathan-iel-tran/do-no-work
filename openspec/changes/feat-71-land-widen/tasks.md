## 1. Tests first
- [x] 1.1 `tests/land_test.sh`: one pass and one fail case per path class (guard incl. a test under `claude/hooks/`, `human_floor`, workflow and `action.yml` / `action.yaml` anywhere, sensitive beating test classification incl. `tests/.envrc`, `e2e/.env`, `test/fixtures/id_rsa`, `tests/certs/x.pem`, `test/x.service`, `.env.test.local`, `secrets.test.yaml`, test, allow, other); test-named files outside a test directory (`app/migrations/test_0042_drop_users.py`, `alembic/versions/abc_test.py`, `app/management/commands/test_purge.py`, `dags/test_export.py`, `docker-entrypoint.d/40-seed_test.sh`, `app/routes/api.test.ts`) and a positive row per test directory are classified; `e2e/Package.swift`, `tests/build.rs`, `tests/noxfile.py`, `e2e/.pnpmfile.cjs`, `internal/test/helpers.go`, `.github/scripts/x_test.sh` and a non-test-named file under `spec/` are not tests; dotenv, SSH and `*.tfvars` names are sensitive; `.terraform.lock.hcl` and `go.work.sum` are lockfiles; every lockfile name at the root, nested and under a test directory is owner merge; an installed `bin/` path is never a test; `land.sh classify` output; a bad list key shape refuses
- [x] 1.2 `tests/claude_review_policy_test.sh`: a policy with `land_allow` and `owner_only` loads and the merged policy drops them; a non-array `land_allow` is rejected

## 2. Code
- [x] 2.1 `claude/skills/land/land.sh`: path classes, `classify` subcommand, new policy keys
- [x] 2.2 `scripts/claude-review-lib/policy-merge.jq`: accept and drop the land keys
- [x] 2.3 `claude/skills/land/SKILL.md`: owner-merge classes; keep the evals under `claude/skills/land/evals/` true

## 3. Docs
- [x] 3.1 `docs/skills.md` (land card), `docs/config.md`
- [x] 3.2 `changelog.d/feat-71.md`
