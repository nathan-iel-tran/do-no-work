## MODIFIED Requirements

### Requirement: Land check
`claude/skills/land/land.sh check <owner/repo> <pr> [--verdict <file>]` SHALL read the PR's head sha, state, draft flag, labels, status check rollup, merge state, head and base branch, and every changed file with its renamed-from path, and SHALL NOT label, comment, post a status or merge. Its last output line SHALL be one of `READY <sha>` (exit 0), `REFUSED: <reasons>` (exit 1), `NEEDS-REVIEW <sha>` (exit 3) or `OWNER-MERGE <url>: owner merge (<reasons>)` (exit 4); a usage or `gh` error SHALL exit 2.

It SHALL refuse when the PR is not open, is a draft, has no checks on its head, has any check that is not completed, or has any check whose conclusion is not success, neutral or skipped. A cancelled check SHALL NOT count when a check with the same name and workflow succeeded. It SHALL refuse when the merge state is anything but `CLEAN`, `HAS_HOOKS` or `BEHIND`.

It SHALL answer owner merge unless every changed and renamed-from path is landable under the path classes of the requirement "Path classes": class test, or class allow, where allow is a match of the land allowlist at the repo root (`claude/skills/**`, `claude/agents/**`, `docs/**`, `changelog.d/**`, `openspec/**`, `tests/**`, `CHANGELOG.md`, `README.md`, `TODO.md`, `PLAN.md`, plus the repo's `land_allow` globs). A path matching the repo's `owner_only` globs (at any depth) SHALL answer owner merge even when allowlisted, and so SHALL a head branch matching the built-in branch list or `owner_only_branches`. The repo lists SHALL be read from `.github/review-policy.json` on the PR's base branch, never its head; a missing file means the built-in lists only, and any other read or parse failure SHALL refuse. One leading `/` SHALL be stripped from each `owner_only`, `human_floor` and `land_allow` glob, and an entry starting with `!` in any of those lists or in `owner_only_branches` SHALL answer owner merge. An empty file list SHALL answer owner merge. Paths and globs SHALL be compared lowercased, except the class-test basename match, which SHALL use the original case (so `handler_TEST.go` is not a test); the guard, sensitive, `human_floor` and `owner_only` comparisons also strip one leading dot per segment, the allow comparison does not, so `.docs/x` is not allowlisted. The base branch SHALL be percent-encoded in the policy request. When the number of files the files API listed differs from the PR's `changedFiles`, or reaches the API's 3000-file cap, it SHALL answer owner merge, since unlisted files cannot be ruled out.

#### Scenario: CI applied REVIEWED
- **WHEN** every check is green, the merge state is clean, every path is allowlisted and the newest `REVIEWED` label or unlabel event is a label by `github-actions[bot]`
- **THEN** the output lists `gh pr merge <pr> -R <owner/repo> --match-head-commit <sha>` and `land.sh after`, and the last line is `READY <sha>`

#### Scenario: Red check
- **WHEN** one check on the head failed
- **THEN** the last line is `REFUSED:` and names the check, and the exit status is 1

#### Scenario: Path off the allowlist
- **WHEN** the PR changes `.github/workflows/ci.yml`, `merge_gate.sh` or `settings.json`, or renames a file away from `claude/hooks/`
- **THEN** the last line is `OWNER-MERGE <url>: owner merge (...)` and the exit status is 4

#### Scenario: land_allow only on the PR head
- **WHEN** the PR's own head adds `land_allow: ["src/**"]` and changes `src/app.sh`, and the base branch has no such entry
- **THEN** the last line is `OWNER-MERGE`

## ADDED Requirements

### Requirement: Path classes
`land.sh check` SHALL classify every changed and renamed-from path into the first matching class of: guard (built-in guard list or the policy's `human_floor`), workflow (any path under `.github/workflows/` or `.github/actions/`, and any file named `action.yml` or `action.yaml`, whatever its directory or name), sensitive (built-in sensitive list or the policy's `owner_only`), lockfile (`package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `bun.lockb`, `go.sum`, `go.work.sum`, `packages.lock.json`, `Package.resolved`, and any name ending in `.lock` or `.lockfile`, containing `.lock.` or `-lock.`, wherever it sits), test, allow (built-in allowlist or the policy's `land_allow`), other. Guard, workflow, sensitive, lockfile and other SHALL answer owner merge. Test and allow SHALL be landable. A sensitive name SHALL beat test classification; the sensitive list SHALL include `id_rsa`, `id_ed25519`, `id_ecdsa` and `id_dsa` keys, `.pem`, `.key`, `.p12`, `.p8`, `.pfx`, `.jks`, `.keystore`, `.gpg`, `.asc` and `.ppk` files, `kubeconfig` names, `.netrc`, `.npmrc`, `.pypirc`, `.pgpass`, `authorized_keys`, `known_hosts`, `.ssh/` paths, `*.env`, `env-*` and `env_*` names, and `*.tfvars`.

A path SHALL be class test only when all of these hold: some directory segment of the path is exactly `test`, `tests`, `__tests__`, `spec` or `e2e`; its file name is exactly one of `*_test.go`, `*_test.sh`, `*_test.py`, `test_*.py`, `*_test.rs`, `*.test.ts`, `*.test.tsx`, `*.test.js`, `*.test.mjs`, `*.spec.ts` or `*.spec.js`, matched in its original case; it is not a dotfile; and it is not under `.claude/`, `claude/`, `bin/`, `drive/` or `.github/` at any depth. A test directory alone SHALL NOT make a file a test, and a test name outside a test directory SHALL NOT make a test. Every other path, app source included, SHALL land only through the allowlist or the repo's own `land_allow`.

`land.sh classify <policy-file> <path>...` SHALL print each path's class without calling `gh`. The policy keys `land_allow`, `owner_only`, `owner_only_branches`, `human_floor` and `first_party_owners` SHALL be arrays of strings, and any other shape SHALL refuse.

#### Scenario: Auth source stays owner merge
- **WHEN** the PR changes `src/lib/auth.ts` and `src/**` is in `land_allow`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Test inside a guard path
- **WHEN** the PR changes `claude/hooks/push_guard_test.sh`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Sensitive name inside a test directory
- **WHEN** the PR changes `tests/.envrc`, `e2e/.env`, `test/fixtures/id_rsa`, `tests/certs/x.pem`, `test/x.service`, `.env.test.local` or `secrets.test.yaml`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: A test directory does not make a test
- **WHEN** the PR changes `e2e/Package.swift`, `internal/test/helpers.go`, `e2e/.pnpmfile.cjs`, `infra/terraform/envs/test/main.tf`, a non-test-named file under `spec/`, or a test-named file outside a test directory such as `app/migrations/test_0042_drop_users.py`, `alembic/versions/abc_test.py`, `app/management/commands/test_purge.py`, `dags/test_export.py`, `docker-entrypoint.d/40-seed_test.sh` or `app/routes/api.test.ts`, and the policy has no `land_allow` for them
- **THEN** the path is class other and the last line is `OWNER-MERGE`

#### Scenario: human_floor is owner merge
- **WHEN** the policy's `human_floor` lists `bin/pr-size` and `bin/**` is in `land_allow`, and the PR changes `bin/pr-size`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Installed script is never a test
- **WHEN** the PR changes `bin/x_test.sh` or `.github/scripts/x_test.sh` and the policy has no `land_allow` for them
- **THEN** the path is class other and the last line is `OWNER-MERGE`

#### Scenario: Workflow stays owner merge
- **WHEN** the PR changes `.github/workflows/ci.yml`, even with `.github/**` in `land_allow`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Action file anywhere
- **WHEN** the PR changes `tools/x/action.yaml`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Lockfile anywhere
- **WHEN** the PR changes any lockfile named above, at the root, nested or under a test directory
- **THEN** the last line is `OWNER-MERGE`

### Requirement: Policy keys shared with CI
`claude-review`'s policy merge SHALL accept the keys `land_allow`, `owner_only`, `owner_only_branches` and `first_party_owners` when each is an array of strings, SHALL leave them out of the merged policy, and SHALL reject any other shape.

#### Scenario: Repo policy with land keys
- **WHEN** `.github/review-policy.json` has `t2` and `land_allow`
- **THEN** the policy loads without an error and the merged policy has no `land_allow` key
