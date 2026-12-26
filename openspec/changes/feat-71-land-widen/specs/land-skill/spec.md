## ADDED Requirements

### Requirement: Path classes
`land.sh check` SHALL classify every changed and renamed-from path into the first matching class of: guard (built-in guard list or the policy's `human_floor`), workflow (any path under `.github/workflows/` or `.github/actions/`, and any file named `action.yml` or `action.yaml`, whatever its directory or name), sensitive (built-in sensitive list or the policy's `owner_only`), lockfile (`package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `bun.lockb`, `go.sum`, `packages.lock.json`, `Package.resolved`, and any name ending in `.lock` or `.lockfile`, wherever it sits), test, allow (built-in allowlist or the policy's `land_allow`), other. Guard, workflow, sensitive, lockfile and other SHALL answer owner merge. Test and allow SHALL be landable. A sensitive name SHALL beat test classification, whether it sits under a test directory or carries a `*.test.*` name; the sensitive list SHALL include `id_rsa`, `id_ed25519`, `id_ecdsa` and `id_dsa` keys, `.pem`, `.key`, `.p12`, `.pfx`, `.jks` and `.keystore` files, and `.netrc`, `.npmrc`, `.pypirc` and `.pgpass`. A path SHALL be class test only when it is not under `.claude/`, `claude/`, `bin/` or `drive/`, its name is not a manifest or lockfile name, its extension is one of `go py rs ts tsx js jsx mjs cjs sh bash rb java kt swift c h cpp`, and its name matches `*_test.*`, `test_*.*`, `*.test.*` or `*.spec.*` or it sits under a `test`, `tests`, `spec` or `e2e` directory; every other file under a test directory SHALL fall to the allow and other rules. `land.sh classify <policy-file> <path>...` SHALL print each path's class without calling `gh`. The policy keys `land_allow`, `owner_only`, `owner_only_branches`, `human_floor` and `first_party_owners` SHALL be arrays of strings, and any other shape SHALL refuse.

#### Scenario: Auth source stays owner merge
- **WHEN** the PR changes `src/lib/auth.ts` and `src/**` is in `land_allow`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Test inside a guard path
- **WHEN** the PR changes `claude/hooks/push_guard_test.sh`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Sensitive name inside a test directory
- **WHEN** the PR changes `tests/.envrc`, `e2e/.env`, `test/fixtures/id_rsa`, `tests/certs/x.pem`, `test/x.service`, `.env.test.local` or `secrets.test.yaml`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: human_floor is owner merge
- **WHEN** the policy's `human_floor` lists `bin/pr-size` and `bin/**` is in `land_allow`, and the PR changes `bin/pr-size`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Non-code file under a test directory
- **WHEN** the PR changes `infra/terraform/envs/test/main.tf`, `k8s/overlays/e2e/deployment.yaml`, `e2e/package.json` or `.claude/skills/e2e/SKILL.md`
- **THEN** the path is not class test and the last line is `OWNER-MERGE`

#### Scenario: Installed script is never a test
- **WHEN** the PR changes `bin/x_test.sh` and the policy has no `land_allow` for `bin/`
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
