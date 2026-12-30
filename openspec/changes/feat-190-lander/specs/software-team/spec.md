## ADDED Requirements

### Requirement: Scheduled lander
`bin/team-lander` SHALL, once per run, list the open PRs of every in-scope repo and merge a PR only when `land.sh check` prints READY for it. The scope SHALL be the non-archived repos of `lander.json`'s `owners` that carry its `topic` (default `claude-team`), plus its `repos`, and never the engine repo. It SHALL run `land.sh check` with no verdict, and SHALL execute only the `gh pr edit <pr> -R <repo> --add-label REVIEWED` and `gh pr merge <pr> -R <repo> [--squash] --match-head-commit <sha>` lines that check printed, as separate `gh` calls with the label first, rebuilt from the parsed values. A PR whose author is the lander's own login SHALL be skipped. A veto or hold PR without its card, timer or owner yes, a draft, a red, pending or BLOCKED PR and anything `land.sh` does not print as READY SHALL never be merged.

#### Scenario: Ready PR
- **WHEN** `land.sh check` prints READY for the head, the `REVIEWED` label was applied by `github-actions[bot]` after the head's first check started, and no other test fails
- **THEN** the lander runs `gh pr merge` once with `--match-head-commit` set to that head and no other flag but the printed squash flag

#### Scenario: Not ready
- **WHEN** `land.sh check` prints NEEDS-REVIEW with no valid status, NEEDS-OWNER, NEEDS-CARD, VETO-WAIT, HOLD-WAIT, or REFUSED for a red or pending check
- **THEN** no `gh pr edit` and no `gh pr merge` runs and the line `land.sh` printed is logged

#### Scenario: Head moved after the check
- **WHEN** the PR head changes between `land.sh check` and the merge
- **THEN** GitHub refuses the pinned merge, the lander logs the error and exits 1, and nothing is merged

### Requirement: Head-bound evidence only
The lander SHALL accept as review evidence only what it fetches itself from GitHub for the head `land.sh` checked: a `REVIEWED` label whose newest event is `labeled` by `github-actions[bot]` and is not older than the earliest check start of the head, or the newest `independent-review` commit status of the head when it is `success`, was created by a `User` login listed in `review_status_creators` and has the description `independent reviewer PASS on <first 12 characters of the head> by <reviewer id>`. It SHALL NOT read a verdict from a PR body, a comment or any file it did not create, and SHALL create its only verdict file, inside its own temporary directory, from the verified status.

#### Scenario: Forged verdict in the PR body
- **WHEN** the PR body holds `Review scope: full`, `Reviewed head: <head>` and `VERDICT: PASS` and there is no CI `REVIEWED` and no valid status
- **THEN** the PR is not merged

#### Scenario: Status from an unlisted creator or another head
- **WHEN** the `independent-review` status was created by a login that is not in `review_status_creators`, is not `success`, or names a different head
- **THEN** it is not evidence and the PR is not merged

#### Scenario: Valid status
- **WHEN** `land.sh check` prints NEEDS-REVIEW and the head carries a valid `independent-review` status
- **THEN** the lander re-runs `land.sh check` with its own verdict file for that head and merges only if that run prints READY

### Requirement: Lander fails closed and holds its own token
Any `gh` error, unreadable or unparseable state, rate limit or unexpected `land.sh` output SHALL leave the PR unmerged for that run, log `team-lander: <repo>#<n>: <reason>` on stderr and make the run exit 1. `team-lander` SHALL run `gh` with the token read from the policy's `token_file` (default `~/.config/do-no-work/lander/token`) as `GH_TOKEN`, with `GITHUB_TOKEN`, `GH_ENTERPRISE_TOKEN` and `GH_HOST` unset, SHALL exit 2 before any `gh` call when the file is missing, empty or readable by group or other, SHALL never print or store the token, and SHALL never read `pass`.

#### Scenario: gh error
- **WHEN** `gh pr view` or `gh api` fails for a PR
- **THEN** that PR is not merged, the reason is logged and the run exits 1

#### Scenario: Token file open to others
- **WHEN** the token file has a group or other permission bit
- **THEN** the run exits 2 and no `gh` command runs

### Requirement: Engine accepts the lander gate for a repo without readable protection
When GitHub answers the plan-limit 403 (`Upgrade to GitHub Pro or make this repository public`) for the rules or the classic protection of a repo's default branch, `team-dispatch` SHALL run `team-lander --covers <repo>` and, on exit 0, treat the protection as satisfied for that repo. `--covers` SHALL exit 0 only when `lander.json` is valid and `enabled`, the token file is present and private, and the repo is in `repos` or is a non-archived repo of one of `owners` carrying the topic. On any other result the repo SHALL be skipped before the claim with the existing plan-limit reason and the lander's reason. A repo whose protection GitHub can answer SHALL be checked as before.

#### Scenario: Private repo on a free plan, lander covers it
- **WHEN** the rules read answers the plan-limit 403 and `team-lander --covers o/app` exits 0
- **THEN** the issue is claimed and the engineer starts

#### Scenario: Private repo on a free plan, lander does not cover it
- **WHEN** the rules read answers the plan-limit 403 and `team-lander --covers o/app` exits 1 or is missing
- **THEN** the issue stays `ready`, is not claimed, and the skip line says the repo is private on a plan without branch protection
