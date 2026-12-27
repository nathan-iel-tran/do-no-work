## ADDED Requirements

### Requirement: Protection preflight before the claim
Before it claims an issue, `team-dispatch` SHALL read the protection of the repo's default branch once per repo per tick. When GitHub answers the plan-limit 403 (`Upgrade to GitHub Pro or make this repository public`), it SHALL skip the repo with a reason that says the repo is private on a plan without branch protection and that the team cannot work it until the owner makes it public, upgrades the plan or removes it from scope. The issue SHALL stay `ready` with no claim, no run record and no engineer, and a dry run SHALL report the same skip. The same plain reason SHALL replace the raw API error wherever the protection is read. Other protection failures SHALL keep their wording and their failed-run path, and the check in `prepare_clone` SHALL still run at launch.

#### Scenario: Private repo on a free plan
- **WHEN** an issue is `ready` in a repo whose rules read answers HTTP 403 `Upgrade to GitHub Pro or make this repository public`
- **THEN** the issue keeps `ready`, `claimed:eng` is never added, no run record is written and the skip line names the plan

#### Scenario: Protected repo
- **WHEN** the default branch is readable and protected
- **THEN** the issue is claimed and the engineer starts as before
