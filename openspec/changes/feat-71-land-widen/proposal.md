## Why
- On 26 Dec, 19 green, fully reviewed PRs across the fleet waited on the owner because `land.sh` answered owner merge: 5 workflow edits, 5 build or deploy scripts, 2 test files on a repo's `owner_only` list, 4 app source or lockfile changes, and 2 real guard or security changes. The owner decided to widen what an agent may land after a fresh full-diff reviewer PASS and green CI, keep guard and security paths owner-only, and keep workflow edits owner merge (a mechanical workflow diff check was drafted and dropped after review: it cannot see step-level `env`, trigger context, disabled tests or fork-network shas).
- `policy-merge.jq` rejects any key it does not know, so a repo policy that carries `land_allow` or `owner_only` makes the current `claude-review` add an error and label every PR `needs-human`. CI and `land.sh` read the same file and must agree on its keys.

## What Changes
- `land.sh check` classifies each changed and renamed-from path in a fixed order: built-in guard paths and the policy's `human_floor` are owner merge (tests included); workflow and local action paths are owner merge whatever their name; test files are landable; built-in sensitive paths (auth and secret handling, runner host config, `.envrc`) and the policy's `owner_only` are owner merge; lockfiles are landable only when an explicit `audit_checks` check run from the GitHub Actions app succeeded on the head; then the existing allowlist plus `land_allow`; anything else is owner merge, as today.
- New policy keys: `audit_checks` (the check-run names that count as the dependency audit; none set means lockfiles stay owner merge) and `first_party_owners` (accepted and validated, unused by `land.sh`).
- New `land.sh classify <policy-file> <path>...` prints each path's class offline, so a repo's policy test calls the shipped matcher instead of copying it.
- `policy-merge.jq` accepts and ignores the `land.sh` keys (`land_allow`, `owner_only`, `owner_only_branches`, `audit_checks`, `first_party_owners`), validating each as an array of strings.
- `SKILL.md`: the owner-merge text lists the new classes.

## Non-goals
- No change to `gate-self-merge`, `review-pass`, any guard hook, deny rule or the `claude-review` tiering. Workflow edits stay owner merge.
- No per-repo policy edits here; each repo widens its own `land_allow` and sets `audit_checks` in its own PR once this lands.
- No change to the default allowlist beyond tests and lockfiles.

## Impact
- This PR changes merge-gate code (`claude/skills/land/`, `scripts/claude-review-lib/policy-merge.jq`), so it is owner merge.
- Agents can land more after a fresh full-diff PASS and green CI: tests outside guard paths and lockfiles with a named audit check run.
- Specs: `land-skill` (added requirements).
- Code: `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `scripts/claude-review-lib/policy-merge.jq`, `tests/land_test.sh`, `tests/claude_review_policy_test.sh`, `docs/skills.md`, `docs/config.md`, `changelog.d/feat-71.md`.
- Installed machines need `dnw-apply` after merge.
