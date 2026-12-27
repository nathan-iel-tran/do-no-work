## ADDED Requirements

### Requirement: Merge grant split in path classes
`land.sh check` and `land.sh classify` SHALL replace the class lockfile and the owner-merge rule for workflows of the requirement "Path classes" of `feat-71-land-widen` with this split. The classes guard, sensitive and workflow SHALL answer owner merge; the classes plain-workflow, build-config, test and allow SHALL land.

Class guard SHALL include, besides the built-in guard list, any file directly in `.github/workflows/` whose lowercased name contains `gate`, `guard`, `review`, `merge`, `queue`, `fork` or `required`, and every file under `claude/skills/land/` except `claude/skills/land/evals/`. Class workflow SHALL be `.github/actions/**`, any file named `action.yml` or `action.yaml`, and any file below a subdirectory of `.github/workflows/`. Class plain-workflow SHALL be any other file directly in `.github/workflows/` that is not sensitive. Class build-config SHALL be a file named `package.json`, `Cargo.toml`, `go.mod`, `go.work`, `pyproject.toml` or `Gemfile`, or a lockfile named in the requirement "Path classes" or `Cargo.lock`, `yarn.lock`, `bun.lock`, `uv.lock`, `poetry.lock`, wherever it sits, that is not guard, workflow or sensitive; the generic lockfile globs (`*.lock`, `*.lockfile`, `*.lock.*`, `*-lock.*`) SHALL count only outside `.claude/`, `claude/`, `bin/`, `drive/` and `.github/`, so `bin/pr-lock.sh` is not build config. Files under the root path `claude/skills/land/evals/` (never a deeper look-alike such as `bin/skills/land/evals/`) that are not guard, workflow, sensitive or build-config SHALL be class test.

When any changed or renamed-from path is class plain-workflow, `land.sh check` SHALL NOT accept a CI-applied `REVIEWED` label as the review and SHALL answer `NEEDS-REVIEW` until `--verdict` names a passing verdict with `Review scope: full` on the head.

#### Scenario: Plain workflow lands
- **WHEN** the PR changes `.github/workflows/actionlint.yml` (the-factory #208), `ci.yml`, `deploy-sites.yml` or `evals.yml`
- **THEN** each path is class plain-workflow and the PR is not owner merge for that path

#### Scenario: Plain workflow needs its own reviewer
- **WHEN** the PR changes `.github/workflows/actionlint.yml`, is green and carries a bot-applied `REVIEWED` label
- **THEN** the last line is `NEEDS-REVIEW <sha>`, and with a full-scope PASS verdict on the head it is `READY <sha>`

#### Scenario: Gate workflow stays owner merge
- **WHEN** the PR changes `.github/workflows/auto-fix-gate.yml` and `bin/pr-checks-gate.sh` (the-factory #232), `golden-review-gate.yml`, `claude-review.yml` or a fork-guard workflow
- **THEN** each path is class guard and the last line is `OWNER-MERGE`

#### Scenario: Build config lands
- **WHEN** the PR changes `Cargo.toml` and `Cargo.lock` (team-watch #46 and #47), `package.json` or `go.mod`
- **THEN** each path is class build-config and the PR is not owner merge for that path

#### Scenario: Token handling stays owner merge
- **WHEN** the PR changes a file whose name contains `token`, such as `bin/team-app-token`, or a workflow named `app-token.yml`
- **THEN** the path is class sensitive and the last line is `OWNER-MERGE`

#### Scenario: Land skill tests land, land.sh does not
- **WHEN** the PR changes `tests/land_test.sh` and `claude/skills/land/evals/x/case.yaml`
- **THEN** the PR is not owner merge for those paths
- **WHEN** it also changes `claude/skills/land/land.sh`
- **THEN** the last line is `OWNER-MERGE`
