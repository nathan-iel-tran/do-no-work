## ADDED Requirements

### Requirement: Path classes
`land.sh check` SHALL classify every changed and renamed-from path into the first matching class of: guard (built-in guard list or the policy's `human_floor`), workflow (any path under `.github/workflows/` or `.github/actions/`, and any file named `action.yml` or `action.yaml`, whatever its directory or name), sensitive (built-in sensitive list or the policy's `owner_only`), lockfile (`package-lock.json`, `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, `go.sum`, `Cargo.lock`, `uv.lock`, `poetry.lock`, `Pipfile.lock`, `pdm.lock`, `Gemfile.lock`, `composer.lock`, `packages.lock.json`, `flake.lock`, `mix.lock` or `pubspec.lock`, wherever it sits), test (never an installer-managed path: `bin/*`, `claude/rules.d/*`, `claude/commands/*`), allow (built-in allowlist or the policy's `land_allow`), other. Guard, workflow, sensitive, lockfile and other SHALL answer owner merge. Test and allow SHALL be landable. A sensitive name SHALL beat test classification, whether it sits under a test directory or carries a `*.test.*` name. `land.sh classify <policy-file> <path>...` SHALL print each path's class without calling `gh`. The policy keys `land_allow`, `owner_only`, `owner_only_branches`, `human_floor` and `first_party_owners` SHALL be arrays of strings, and any other shape SHALL refuse.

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
