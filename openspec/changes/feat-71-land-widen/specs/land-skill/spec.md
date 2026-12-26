## ADDED Requirements

### Requirement: Path classes
`land.sh check` SHALL classify every changed and renamed-from path into the first matching class of: guard (built-in guard list or the policy's `human_floor`), test, sensitive (built-in sensitive list or the policy's `owner_only`), lockfile, workflow, allow (built-in allowlist or the policy's `land_allow`), other. Guard, sensitive and other SHALL answer owner merge. Test and allow SHALL be landable. A lockfile SHALL be landable only when a check named in the policy's `audit_checks` (or, with no `audit_checks`, a check whose name matches `audit`, `vuln`, `osv` or `dependency-review`) concluded `SUCCESS` on the head. A workflow file SHALL be landable only when the workflow diff check passes. `land.sh classify <policy-file> <path>...` SHALL print each path's class without calling `gh`. The policy keys `audit_checks` and `first_party_owners` SHALL be arrays of strings, and any other shape SHALL refuse.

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

#### Scenario: Lockfile without an audit
- **WHEN** the PR changes `uv.lock` and no audit check succeeded on the head
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Lockfile with a green audit
- **WHEN** the PR changes `go.sum`, the policy's `audit_checks` is `["govulncheck"]` and a check `govulncheck` succeeded on the head
- **THEN** the PR can reach `READY`

### Requirement: Workflow diff check
For each changed `.github/workflows/*.yml` or `*.yaml` file, `land.sh check` SHALL run `workflow-check.py` on the file's patch from the files API and the file's content at the merge base and at the head. The check SHALL fail, and the path SHALL answer owner merge, when: the file status is not `added` or `modified`; the patch is missing, malformed, or disagrees with either file version or with the entry's additions and deletions; either file version uses an anchor, alias, merge key, tag, explicit key, directive, extra document, multi-line flow collection, unclosed quote, hex escape or tab indentation on a structural line; a changed line or any of its YAML ancestors contains `permissions`, `secrets`, `token`, `runs-on`, `pull_request_target`, `workflow_run`, `self-hosted` or `environment` (case-insensitive); a changed line under `strategy:` belongs to a job whose `runs-on` is an expression or a block value; a changed line splits an expression across lines, builds a name with `[`, `format(`, `join(`, `tojson(` or `fromjson(`, or holds a non-ASCII character; or an added `uses:` is not `owner/repo[/path]@<40 hex>`, is local or `docker://`, or names a third-party action that no removed `uses:` line of the same file named. A missing `python3`, a `gh` failure or a checker error SHALL fail the check. A new file SHALL be checked as all added lines.

#### Scenario: Cache step only
- **WHEN** the workflow diff only adds an `actions/cache` step pinned to a 40-hex sha
- **THEN** the check passes and the PR can reach `READY`

#### Scenario: Value change under an unchanged permissions key
- **WHEN** the diff changes `contents: read` to `contents: write` under an unchanged `permissions:` line
- **THEN** the last line is `OWNER-MERGE` and names the workflow

#### Scenario: Unpinned action
- **WHEN** the diff adds `uses: actions/setup-node@v4`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Renamed workflow
- **WHEN** the PR renames `.github/workflows/ci.yml`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Patch unreadable
- **WHEN** the files API entry for a workflow has no patch
- **THEN** the last line is `OWNER-MERGE`

### Requirement: Policy keys shared with CI
`claude-review`'s policy merge SHALL accept the keys `land_allow`, `owner_only`, `owner_only_branches`, `audit_checks` and `first_party_owners` when each is an array of strings, SHALL leave them out of the merged policy, and SHALL reject any other shape.

#### Scenario: Repo policy with land keys
- **WHEN** `.github/review-policy.json` has `t2` and `land_allow`
- **THEN** the policy loads without an error and the merged policy has no `land_allow` key
