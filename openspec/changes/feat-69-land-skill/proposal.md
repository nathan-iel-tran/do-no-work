## Why
- A skills audit on 25 Dec counted 99 PRs landed in 14 days by hand-assembled command sequences (115 `gh pr merge`, 69 `REVIEWED` labels, 87 `dnw-apply`). 17 of those commands chained the label and the merge in one call and 43 merges had no `--match-head-commit`, both against the owner's merge rule. `pr-wait-merged` was never called.
- The owner narrowed the fleet merge grant on 25 Dec: a PR that touches an owner-only path (hooks, deny rules, workflows, push-guard and gate scripts, `review-pass`, merge-gate code, sandbox) or comes from a team-mechanic branch is owner-merge only. The hand sequence has no step that checks this.

## What Changes
- New skill `claude/skills/land/` with `SKILL.md` and a deterministic `land.sh`.
- `land.sh check <owner/repo> <pr> [--verdict <file>]` reads the head sha, labels, checks, mergeability, head branch and changed files (renamed-from paths included) in one read. It refuses on a red or pending check, no checks, a draft, a closed PR, a merge state other than clean, behind or has-hooks, a reviewer verdict that is not PASS or that names another head. It answers owner merge, with the PR link, unless every file is on an allowlist (skills, agent cards, docs, changelog, OpenSpec, tests, the top-level notes files, plus `land_allow` from the repo's `.github/review-policy.json` on the base branch), and for a policy `owner_only` path or a team-mechanic branch. A denylist of guard paths was tried first and three reviews each found paths it missed.
- When CI applied `REVIEWED` (the newest `REVIEWED` label event is by `github-actions[bot]` and no unlabel followed it) it needs no verdict. Otherwise it needs a reviewer verdict file whose `Reviewed head:` line equals the head sha.
- It never labels, posts or merges. On success it prints the commands to run, one per line, each as its own call: `review-pass` (do-no-work, `needs-human`), `gh pr edit --add-label REVIEWED` (when the label is missing), `gh pr merge --match-head-commit <sha>` with `--squash` only when the base branch has no merge queue, then `land.sh after`. The session runs them itself so `gate-self-merge` still sees the literal label and merge commands.
- `land.sh after <owner/repo> <pr>` waits with `pr-wait-merged`, prints the merge commit, and for do-no-work runs `dnw-apply` and prints its last line.

## Non-goals
- No change to `gate-self-merge`, `review-pass`, `pr-wait-merged`, the review policy or any guard hook. The gate stays the boundary; `land` is the happy path in front of it.
- No restack of child PRs and no worktree removal (later, once `land` has run on real merges).
- No edit to `autobuild`; it can point at `land` once this has landed real PRs.

## Impact
- Touches no guard hook and no deny rule. An agent can do nothing afterwards that it could not before: `land.sh` only reads, and every write is a command the session runs through the existing hooks.
- Specs: new capability `land-skill`.
- Code: `claude/skills/land/SKILL.md`, `claude/skills/land/land.sh`, `claude/skills/land/evals/`, `tests/land_test.sh`, `docs/skills.md`, `docs/REFERENCE.md`, `changelog.d/feat-69.md`.
- Installers place `claude/skills/<name>/` whole already; installed machines need only `dnw-apply`.
