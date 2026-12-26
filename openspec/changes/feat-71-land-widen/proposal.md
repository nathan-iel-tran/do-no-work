## Why
- On 26 Dec, 19 green, fully reviewed PRs across the fleet waited on the owner because `land.sh` answered owner merge: 5 workflow edits, 5 build or deploy scripts, 2 test files on a repo's `owner_only` list, 4 app source or lockfile changes, and 2 real guard or security changes. The owner decided (27 Dec: "drop lockfiles") that an agent may land tests, app source and non-guard scripts after a fresh full-diff reviewer PASS and green CI, while guard and security paths, lockfiles and workflow edits stay owner merge (a mechanical workflow diff check was drafted and dropped after review: it cannot see step-level `env`, trigger context, disabled tests or fork-network shas).
- `policy-merge.jq` rejects any key it does not know, so a repo policy that carries `land_allow` or `owner_only` makes the current `claude-review` add an error and label every PR `needs-human`. CI and `land.sh` read the same file and must agree on its keys.

## What Changes
- `land.sh check` classifies each changed and renamed-from path in a fixed order: built-in guard paths and the policy's `human_floor` are owner merge (tests included); workflow and local action paths, and `action.yml` / `action.yaml` anywhere, are owner merge whatever their name; built-in sensitive paths (auth and secret handling, runner host config, `.envrc`) and the policy's `owner_only` are owner merge and beat test classification; every lockfile is owner merge wherever it sits; test files are landable, except installer-managed paths (`bin/*`, `claude/rules.d`, `claude/commands`), which are never tests; then the existing allowlist plus `land_allow`; anything else is owner merge, as today.
- New policy key `first_party_owners` (accepted and validated, unused by `land.sh`), plus `land_allow`, `owner_only` and `owner_only_branches` which `land.sh` already read.
- New `land.sh classify <policy-file> <path>...` prints each path's class offline, so a repo's policy test calls the shipped matcher instead of copying it.
- `policy-merge.jq` accepts and ignores the `land.sh` keys (`land_allow`, `owner_only`, `owner_only_branches`, `first_party_owners`), validating each as an array of strings.
- `SKILL.md`: the owner-merge text lists the new classes.

## Non-goals
- No change to `gate-self-merge`, `review-pass`, any guard hook, deny rule or the `claude-review` tiering. Workflow and lockfile edits stay owner merge.
- No lockfile audit path and no `audit_checks` key.
- No change to this repo's `.github/review-policy.json`.
- No per-repo policy edits here; each repo widens its own `land_allow` in its own PR once this lands.

## Impact
- This PR changes merge-gate code (`claude/skills/land/`, `scripts/claude-review-lib/policy-merge.jq`), so it is owner merge.
- Agents can land more after a fresh full-diff PASS and green CI: tests outside guard and sensitive paths, plus `land_allow` source.
- Specs: `land-skill` (added requirements).
- Code: `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `scripts/claude-review-lib/policy-merge.jq`, `tests/land_test.sh`, `tests/claude_review_policy_test.sh`, `docs/skills.md`, `docs/config.md`, `changelog.d/feat-71.md`.
- Installed machines need `dnw-apply` after merge.
