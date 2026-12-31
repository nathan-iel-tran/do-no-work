## Approach
One small script decides nothing about a PR itself. `land.sh check` (the land skill) classifies; `team-lander` supplies head-bound evidence, runs the check, and executes only the two commands the check prints.

## Policy file
`$TEAM_CONFIG_DIR/lander.json`, private, next to `config.json`. Unknown keys, wrong types and bad JSON make every command exit 2 with no merge.

| Key | Meaning |
|---|---|
| `enabled` | Required boolean. `false` makes `team-lander` exit 0 doing nothing and `--covers` answer no |
| `owners` | Required non-empty array. Each owner is searched once for the topic |
| `topic` | GitHub topic, default `claude-team` |
| `repos` | Extra `owner/repo` entries in scope without the topic |
| `review_status_creators` | Logins allowed to have created the `independent-review` status. Empty or absent turns the status path off |
| `token_file` | Path (absolute or `~/`) to the token, default `~/.config/do-no-work/lander/token` |

The engine repo is never in scope (it merges through a session: `land.sh after` runs `dnw-apply` there), and an archived repo never is.

## Evidence
Both kinds exist in the fleet today; the lander uses both and nothing else.

1. CI `REVIEWED`. `claude-review.yml` removes `REVIEWED` and `needs-human` at the start of every run on a new head and applies `REVIEWED` only after reviewing that head. `land.sh check` already requires that the newest label event is `labeled` by `github-actions[bot]` and refuses it for a plain-workflow edit or a `needs-human` PR. The lander adds the check `gate-self-merge` makes: the label event is not older than the earliest check start of the head, so a label left over from an earlier head is not accepted if the review run never started for the new one.
2. `independent-review` status. `review-pass` posts it on a commit sha after it checked a full-scope PASS for that sha. It is bound to the commit, not to the PR, so a push leaves it on the old sha. The lander accepts it only when the newest `independent-review` status of the head is `success`, was created by a `User` login in `review_status_creators` and its description is exactly `independent reviewer PASS on <first 12 of the head> by <id>`. Only the owner's own login can create it through `review-pass`; the engineer App token has no `statuses` permission. This is the same test `gate-self-merge` applies (`head_bound_review_ok`).

How the lander reuses `land.sh` for the status path: `land.sh check <repo> <pr>` with no verdict answers `NEEDS-REVIEW <sha>` (exit 3) only after every other test passed (open, not a draft, mergeable, checks green, no owner-only path, no team-mechanic branch). On that answer the lander fetches the status itself. If it is valid it writes a verdict file into its own `mktemp -d` directory from the head it fetched (`Review scope: full`, `Reviewed head: <sha>`, `VERDICT: PASS`) and runs `land.sh check ... --verdict <that file>`, so `land.sh` prints the `run:` lines. The file is created from GitHub evidence by the lander and deleted on exit; no file or text from a PR, a comment or the filesystem outside that directory is ever read as a verdict. If the head moved between the two checks `land.sh` answers `verdict is for another head` and the PR is skipped.

## One PR
1. `gh pr list` per in-scope repo. A PR whose author is the lander's own login (`gh api user`) is skipped.
2. `land.sh check` with `LAND_UNKNOWN_TRIES=1` (an UNKNOWN merge state waits for the next tick instead of sleeping a minute per PR).
3. Exit 0 and last line `READY <sha>`: the REVIEWED path (freshness test above). Exit 3: the status path. Exit 1 (REFUSED), 4 (NEEDS-OWNER or NEEDS-CARD, which also cover the team-mechanic branch), 5 (an answer of an older `land.sh`), 6 (HOLD-WAIT) and anything else: skip with the last line logged.
4. `land.sh` prints `run:` lines. The lander accepts exactly `gh pr edit <pr> -R <repo> --add-label REVIEWED`, `gh pr merge <pr> -R <repo> [--squash] --match-head-commit <sha>` and the `bash <land.sh> after <repo> <pr>` wait line (never run). A `review-pass` line, any other line, a repo, number or sha that differs from the one checked, or no merge line fails closed. It rebuilds the two `gh` calls from the parsed values and runs them as separate calls: label first, merge second. The merge pin is the head `land.sh` printed; GitHub refuses the merge when the head moved, so a push after the check cannot be merged.

## Fail closed
Every `gh` call goes through one function that logs the error and returns failure. A failed call ends that PR's run with `team-lander: <repo>#<n>: <reason>` on stderr and a non-zero final exit (1), so the systemd unit shows failed. A failed topic search skips that owner. A rate limit is a `gh` error. Skips that are not errors (not ready, needs owner, waiting, needs review) exit 0.

## Token
`gh` runs with `GH_TOKEN` read from `token_file`, and `GITHUB_TOKEN`, `GH_ENTERPRISE_TOKEN` and `GH_HOST` are unset. The file must exist, be non-empty and have no group or other permission bits, or the run exits 2 before any `gh` call. The token is never printed and never written anywhere. It needs a login (`gh api user`), so it is a fine-grained or classic PAT of a dedicated machine user, not an installation token. The README lists the scopes as an owner action; the lander never reads `pass`.

## Engine
`team-dispatch` `protection_read` calls `team-lander --covers <repo>` (sibling of the script) at the two places where GitHub answers the plan-limit 403. `--covers` exits 0 only when the policy is valid and `enabled`, the token file is present and private, and the repo is in `repos` or is a non-archived repo of one of `owners` carrying the topic (one `gh api repos/<repo>`). Exit 0 sets no protection gap and the repo is dispatched. Any other exit keeps the fix-114 skip and appends the lander's reason. Protection that GitHub can answer is still required as before: the lander replaces only the part GitHub cannot show. Enabling or disabling the timer is not read, so `--covers` says the gate is configured, not that the timer is running; the unit status is the owner's.

## Units
`examples/team/systemd/dnw-team-lander.service` (oneshot, `EnvironmentFile`-free: the script reads the token file itself, `TEAM_CONFIG_DIR` set by the owner) and `.timer` (`OnBootSec=2min`, `OnUnitActiveSec=10min`). They are examples the owner copies to `~/.config/systemd/user/` because a timer that merges is opt-in. `Nice=10` and `IOSchedulingClass=idle` keep it on the light lane.

## Tests
`tests/team_lander_test.sh` runs the real `land.sh` and `team-lander` against one fake `gh` (stub_lib shim): READY merges with the label and merge calls separate and pinned; NEEDS-REVIEW without a status, NEEDS-OWNER, HOLD-WAIT, red and pending checks skip; a head that moves after the check makes the merge fail and is logged; a forged `VERDICT: PASS` in the PR body, a comment and a stray file is ignored; every `gh` failure class fails closed; the team-mechanic branch is skipped; a status by an unlisted creator or for another head is not evidence; a stale label is not evidence; the lander's own PR is skipped; token file checks; scope. `tests/team_lander_gate_test.sh` covers the engine side with the plan-limit fixture.
