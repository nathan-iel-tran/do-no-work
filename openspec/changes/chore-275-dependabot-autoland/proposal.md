## Why
- 22 Dependabot PRs are open across the fleet and each waits for a human. team-watch#110 bumps `taiki-e/install-action` 2.91.11 to 2.91.12 in `.github/workflows/ci.yml`; `land.sh check` prints `tier: hold (hold path .github/workflows/ci.yml; workflow-weakening ... (under uses:))` and then NEEDS-OWNER, because the repo policy lists `.github/workflows/*` as `owner_only` and any `uses:` change is a veto.
- Dependabot PRs get no repo secrets in Actions, so the CI `claude-review` check never runs on them (team-watch#110 has no such check at all) and no `REVIEWED` label is applied: nothing reviews them.

## What changes
- `land.sh`: a PR whose author is `app/dependabot` and whose every commit has only `dependabot[bot]` as author, and whose workflow file diff changes only the ref of a third-party step `uses:` (same `owner/action[/path]`, not local, not a gate, review, merge or guard action), no longer gets the workflow path's `owner_only` hold or the `under uses:` veto for that file. `workflow_diff.py --bump` judges the parsed trees. Every other file of the PR keeps its tier; `human_floor` still applies to the workflow path.
- New `bin/team-deps`: nightly, for each open Dependabot PR of the lander's in-scope repos, skip unless every updated dependency is a semver patch or minor bump, the head commit is at least 3 days old, and `land.sh check` asks for a review (NEEDS-REVIEW: green, auto tier). Then run a fresh Opus full-diff `reviewer` pass on the exact head with no tools, save the verdict to `~/.claude/verdicts/<repo>-<pr>-<sha7>.md`, and on PASS run `review-pass` so `team-lander` merges it on its next run. On BLOCK it comments the findings once and never retries that head.
- A nightly unit example for systemd and launchd, docs, spec deltas and tests.

## Non-goals
- No change to `team-lander`, `review-pass`, the guard hooks or the deny rules.
- `team-deps` never labels or merges.
- Major bumps, unparsable versions and dependency files that `land.sh` tiers hold or veto stay with the owner.

## Impact
- Threat: an agent opens a PR that looks like Dependabot. The author and every commit author are checked on GitHub's own record; one extra commit or a `Co-authored-by` author ends the exemption. The exemption is a tree comparison, not a text match: any other change in the workflow file keeps the old tier. A compromised upstream tag is met by the 3-day age floor (proxy: the head commit date, which Dependabot renews whenever it rewrites the PR) and an Opus review of the exact head.
- `land.sh` is a land-self veto path and the new systemd units match the sensitive `*.service` and `*.timer` names: the owner approved the card on 2 Jan 2027 and merges.
- Installers: `bin/team-deps` is picked up by the `bin/*` glob in both installers.
