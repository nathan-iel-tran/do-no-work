## ADDED Requirements

### Requirement: Path classes
`land.sh check` SHALL classify every changed and renamed-from path into the first matching class of: guard (built-in guard list or the policy's `human_floor`), workflow (any path under `.github/workflows/` or `.github/actions/`, whatever its name), test (never a lockfile), sensitive (built-in sensitive list or the policy's `owner_only`), lockfile, allow (built-in allowlist or the policy's `land_allow`), other. Guard, sensitive, workflow and other SHALL answer owner merge. Test and allow SHALL be landable. A lockfile SHALL be landable only when the policy's `audit_checks` is non-empty and the head has a completed, successful check run, created by the `github-actions` app, whose name is in `audit_checks`; a commit status, any other run, a read failure or an absent `audit_checks` SHALL answer owner merge. `land.sh classify <policy-file> <path>...` SHALL print each path's class without calling `gh`. The policy keys `audit_checks` and `first_party_owners` SHALL be arrays of strings, and any other shape SHALL refuse.

#### Scenario: Auth test is landable
- **WHEN** the PR changes only `tests/test_deploy_auth.py` and the policy lists it in `owner_only`
- **THEN** the path is class test and the PR can reach `READY`

#### Scenario: Auth source stays owner merge
- **WHEN** the PR changes `src/lib/auth.ts` and `src/**` is in `land_allow`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Test inside a guard path
- **WHEN** the PR changes `claude/hooks/push_guard_test.sh`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: human_floor is owner merge
- **WHEN** the policy's `human_floor` lists `bin/pr-size` and `bin/**` is in `land_allow`, and the PR changes `bin/pr-size`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Workflow stays owner merge
- **WHEN** the PR changes `.github/workflows/ci.yml`, even with `.github/**` in `land_allow`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Lockfile without audit_checks
- **WHEN** the PR changes `uv.lock` and the policy has no `audit_checks`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Lockfile with a green audit run
- **WHEN** the PR changes `go.sum`, `audit_checks` is `["govulncheck"]` and a `github-actions` check run `govulncheck` succeeded on the head
- **THEN** the PR can reach `READY`

#### Scenario: Audit as a commit status
- **WHEN** the only `govulncheck` success on the head is a commit status
- **THEN** the last line is `OWNER-MERGE`

### Requirement: Policy keys shared with CI
`claude-review`'s policy merge SHALL accept the keys `land_allow`, `owner_only`, `owner_only_branches`, `audit_checks` and `first_party_owners` when each is an array of strings, SHALL leave them out of the merged policy, and SHALL reject any other shape.

#### Scenario: Repo policy with land keys
- **WHEN** `.github/review-policy.json` has `t2` and `land_allow`
- **THEN** the policy loads without an error and the merged policy has no `land_allow` key
