## ADDED Requirements

### Requirement: bin scripts under the land grant
The built-in land allowlist of `land.sh check` SHALL include `bin/**` at the repo root. `bin/team-lib.sh`, `bin/team-dispatch`, `bin/repo-bootstrap` (ruleset and review token setup), `bin/review-*` (review rollout and pin bumps), `bin/team-mechanic` (mechanic branch names and the needs-human label), `bin/dnw-apply` (the owner alert for guard changes) `bin/callrec` (reads a stored credential) and `bin/team-security` (sandbox settings and tools of the model pass over untrusted repos) SHALL be class guard, so they answer owner merge together with every `bin/` file that already matches the guard or sensitive lists. Any file directly in `.github/workflows/` whose lowercased name contains `approv` SHALL be class guard.

#### Scenario: bin script lands
- **WHEN** the PR changes only `bin/ci-wait` (do-no-work #188)
- **THEN** the path is class allow and the PR is not owner merge for it

#### Scenario: Credential and gate scripts stay owner merge
- **WHEN** the PR changes `bin/team-lib.sh`, `bin/team-dispatch`, `bin/dnw-apply`, `bin/review-rollout` or `bin/repo-bootstrap`
- **THEN** the last line is `OWNER-MERGE`

#### Scenario: Approval workflow stays owner merge
- **WHEN** the PR changes `.github/workflows/auto-approve.yml`
- **THEN** the path is class guard and the last line is `OWNER-MERGE`
