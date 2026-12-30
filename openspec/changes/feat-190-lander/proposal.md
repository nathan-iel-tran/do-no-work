## Why
- Native auto-merge and branch-protection reads on a private repo need GitHub Pro. On 27 Dec 2026 `team-dispatch` claimed personal-website#259 and failed it with `cannot verify the protection of the default branch main ... Upgrade to GitHub Pro or make this repository public`. Since fix-114 the same repo is skipped before the claim, so personal-website#259 and every other issue in a private repo on a free plan has stayed `ready` and unworked for 2 days.
- Ready PRs in those repos wait for a human to run `land` and merge them, because nothing else on a free plan can merge on a verified review.
- The owner approved a scheduled lander that merges only what `land.sh check` prints as READY, and an engine that accepts the lander's own gate as the stand-in for the protection it cannot read.

## What changes
- New `bin/team-lander`, run every 10 minutes from a systemd user timer on the NUC. For each open PR of each in-scope repo (the `claude-team` topic under the policy's owners, plus the policy's `repos`) it runs `land.sh check`, and only on READY it adds `REVIEWED` when `land.sh` printed that step and merges with `--match-head-commit <head>`, as two separate `gh` calls.
- Review evidence is only what the lander fetches itself from GitHub for the exact head: the `REVIEWED` label that `github-actions[bot]` applied (when `land.sh` accepts it and the label is newer than the head's first check), or the `independent-review` commit status that `review-pass` posts, created by a login the policy lists, with a description naming the head. It never reads a local verdict file, a PR body or a comment as a verdict.
- It never merges an owner-only path, a team-mechanic branch, a draft, a red, pending or BLOCKED PR, or its own login's PR, and any `gh` error, unreadable state or rate limit means no merge for that PR on that run, with the reason logged.
- It runs under its own token read from a file with no group or other access. Installing the token and enabling the timer are owner steps in the README.
- `team-dispatch`: when the protection read answers the plan-limit 403, the repo is accepted if `team-lander --covers <repo>` says the lander's gate covers it (policy valid and enabled, token file present and private, repo in scope). Otherwise the skip of fix-114 stays. A repo whose protection is readable is checked exactly as before.
- New `examples/team/lander.json`, `examples/team/systemd/dnw-team-lander.{service,timer}`, `docs/team.md`, `docs/scripts.md`, `docs/config.md`, `docs/REFERENCE.md` and README entries.

## Non-goals
- No change to `land.sh`, `review-pass`, `gate-self-merge`, the guard hooks or the deny rules.
- No GitHub App or installation-token support for the lander (it reads its own login with `gh api user`).
- No merge of the engine repo: its merges stay with a session because `land.sh after` runs `dnw-apply` there.
- No `team-schedule` unit: a timer that can merge is enabled by the owner on purpose, never as a side effect of `team-schedule install`.
- No retry inside a run: a PR that fails closed waits for the next tick.

## Impact
- Guard hooks and deny rules: no change. `bin/team-lander` merges, so it is merge-gate code. `land.sh check` answers OWNER-MERGE for this PR because the unit files match the sensitive globs `*.service` and `*.timer`, and the owner merges it.
- What an agent could do afterwards that it could not before: get a PR merged without a human, but only by producing head-bound evidence it cannot write: `github-actions[bot]` applying `REVIEWED` after the head's checks started, or an `independent-review` status created by a login the owner lists. A forged verdict in a PR body or a local file does nothing. A push after the pass moves the head, the evidence no longer matches and the pin refuses the merge.
- Trade-off the owner accepts: the plan-limit 403 means GitHub does not enforce protection on that repo, not only that it cannot show it. A covered repo is dispatched with no server-side block on a direct push, force push or deletion of its default branch; the engineer's deny list and the host push guard stay the only stop for those, and the lander gates only the PRs it merges. This supersedes the fix-114 skip for covered repos only.
- Already-installed machines: `dnw-apply` installs the script. The owner creates the token file and `lander.json`, copies the two unit files and enables the timer (README).
- Installers: `bin/team-lander` is picked up by the `bin/*` glob in both installers.
