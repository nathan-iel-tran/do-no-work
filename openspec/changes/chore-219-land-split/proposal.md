## Why
- On 27 Dec 2026 the owner split the fleet merge grant: plain workflow files, build config and the land skill's tests are back under the grant, while hooks, the push guard, merge-gate code, the sandbox, credential and token handling and team-mechanic branches stay owner-merge. `land.sh check` still answered OWNER-MERGE for every workflow and lockfile, so the-factory #208 (`actionlint.yml`) and team-watch #46 and #47 (`Cargo.toml`) needed the owner although the grant covers them.
- The old rule is named by the `Path classes` requirement of `feat-71-land-widen` (workflow and lockfile are owner merge) and its scenarios "Workflow stays owner merge" and "Lockfile anywhere".

## What changes
- `land.sh check` and `classify` add the classes `plain-workflow` (a file directly in `.github/workflows/` that is not a gate workflow, not sensitive) and `build-config` (manifests and lockfiles). Both land.
- A workflow whose name contains `gate`, `guard`, `review`, `merge`, `queue`, `fork` or `required` is class guard. `.github/actions/`, `action.yml` and workflows in a subdirectory stay class workflow (owner merge). A sensitive name (token, secret, runner setup) still beats plain-workflow and build-config.
- `claude/skills/land/evals/` lands as class test; the rest of `claude/skills/land/` (`land.sh`, `SKILL.md`) stays guard.
- A PR that changes a plain workflow never takes the CI-applied `REVIEWED` label as the review: a workflow on the PR runs with the same actor that applies the label, so `check` answers `NEEDS-REVIEW` until a full-scope verdict on the head is passed.
- This repo's `.github/review-policy.json` has no `owner_only` list, so there is nothing to update there; the built-in lists carry the split.
