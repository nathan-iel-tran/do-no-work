## MODIFIED Requirements

### Requirement: CI runs the check
`.github/workflows/ci.yml` SHALL run `scripts/changelog.sh check` on every pull request and on every push to `main` whose tests are not skipped. A push whose merge group already passed the test jobs on the same commit skips them, as the requirement "A push to main does not repeat the tests a merge group passed" says, and so skips this step; the merge group run ran it on that commit.

#### Scenario: PR with a malformed fragment
- **WHEN** a pull request adds `changelog.d/oops.md`
- **THEN** the `Changelog fragments` step fails

#### Scenario: Push that a merge group already tested
- **WHEN** a push to `main` lands a commit whose merge group run passed the test jobs
- **THEN** the push run does not run the `Changelog fragments` step again
