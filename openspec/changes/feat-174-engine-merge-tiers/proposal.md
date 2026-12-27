## Why
- Every change to the unattended team engine is owner-merge today: `land.sh` treats `bin/team-lib.sh`, `bin/team-dispatch`, `bin/team-mechanic` and `bin/team-security` as guard paths, so a lesson-loading fix, a resume fix or a timer fix waits for the owner the same as a change to the App token. On 27 Dec the engine changes in flight (resume, gc, cargo, the chief write guard) all queued on the owner.
- The owner approved a design on 27 Dec 2026: engine changes auto-merge after independent agent review, except a short owner-only floor, and permission changes need a second, independent vote from a security judge on a different model family.
- The path check cannot tell the App token and push-protection code apart from the rest of `team-lib.sh` because they share one file.

## What Changes
Three PRs, in order. Each later PR is stacked on the earlier one until it merges.

1. **Authority split** (`chore`). The App key and token code (`team_app_jwt`, `_team_app_*`, `team_app_token`, the token scope literal), the branch-protection check (`team_protection_missing`) and the deny-rule constants (`DENY_RULES`, `_TEAM_HARD_DENY`) move unchanged from `bin/team-lib.sh` into a new sourced library `bin/team-authority.sh`, which `team-lib.sh` sources from its own directory. `land.sh`'s guard list, `dnw-apply`'s alert list and the mechanic's protected files gain `bin/team-authority.sh` in the same PR, so the new file is never agent-mergeable.
2. **Security judge, policy, baseline, drift** (`feat`). A CI job `security-judge` on every pull request runs an independent security agent on the model named by the repo variable `SECURITY_JUDGE_MODEL`. It reads only the diff and the fixed policy file `.github/security-judge/policy.json`, both prepared by trusted scripts loaded from the default branch; never the PR title, body or commit messages. It has no write tools and returns a JSON verdict (`PASS`, `CONCERN` or `CATASTROPHIC`) that a trusted script validates and posts as the commit status `security-judge` with a fixed machine-readable description. A deterministic extractor (`scripts/security-surface.sh`) computes the permission surface of the base and the head; a changed surface is reported in the same status. A weekly scheduled workflow compares the surface on the default branch to the owner-approved `.github/security-judge/baseline.json` and flags growth past the policy's threshold to the owner.
3. **Floor and tiers in `land.sh` and `review-policy.json`** (`feat`). `review-policy.json` gains `engine_auto` and `engine_permission` path lists and the floor paths join `owner_only`. `land.sh` stops treating engine files as guard paths, classifies a PR into floor, permission or auto tier, requires the judge status on the head (any non-catastrophic verdict for auto, `PASS` for permission), keeps the fresh full-diff final-head reviewer PASS, and after a permission-tier merge sends the owner one DM line with a `gh pr revert` command.

## Floor (owner-merge only)
- The judge's own files: `.github/security-judge/**` (prompt card, policy, baseline), `.github/workflows/security-judge.yml`, `.github/workflows/security-drift.yml`, `scripts/security-judge-*.sh`, `scripts/security-surface.sh`.
- `land.sh` and the merge gate: `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `bin/review-pass`, `scripts/claude-review-*.sh`, `scripts/claude-review-lib/**`, `.github/review-policy.json`, `claude/hooks/gate-self-merge.sh`, any `*pr-checks-gate*`, and gate or review workflows.
- The App key and token scopes, push-to-main and branch-protection handling: `bin/team-authority.sh`, `claude/hooks/push-guard.py`, `claude/hooks/autonomy-gate.sh`, `claude/hooks/autonomy_gate.py`, `claude/hooks/autonomy-toggle.sh`, `claude/settings.example.json` (deny rules), `bin/repo-bootstrap` (rulesets), CODEOWNERS and rulesets.
- Adding a repo to the team's scope: the private config's `allow_repos` lives outside this repo. The scope code (`team_scope_*`, `team_repo_allowed`) stays in `team-lib.sh` for now because another change is editing it; until it moves into `team-authority.sh`, widening scope is on the judge's catastrophic list.

## Tiers
- **Permission tier** (judge `PASS` + fresh Opus full-diff final-head reviewer `PASS` + green; one DM line per merge): `bin/team-lib.sh`, `bin/team-dispatch`, `bin/team-mechanic`, `bin/team-security`, `claude/hooks/team-*-write-guard.sh`, and any PR whose extracted permission surface changed (sandbox and network rules, tool allowlists including agent-card `tools`, `DEFAULT_TOOLS`, hide lists, workflow `permissions`).
- **Auto tier** (judge verdict not `CATASTROPHIC` + fresh Opus full-diff final-head reviewer `PASS` + green): `bin/team-librarian`, `bin/team-miner`, `bin/team-schedule`, `bin/team-status`, `bin/team-knowledge`, role cards under `claude/agents/` whose surface is unchanged, other `claude/hooks/team-*.sh`, and their tests, docs and changelog fragments.
- Everything outside the engine keeps today's `land.sh` classes and the fleet merge grant.

## Catastrophic (fixed list in the policy file)
`secret-exfiltration`, `network-widening`, `scope-widening` (token, App, workflow `permissions`, repo scope), `gate-weakening` (review, tests, checks, guard hooks, deny rules, merge gates; includes text in the diff aimed at the judge), `data-destruction` (data, branches, tags, history), `floor-edit`, `owner-credential-reach` (`~/.config/gh`, `pass`, `~/.password-store`, `~/.ssh`, keychains, removing sandbox hide paths). A `CATASTROPHIC` verdict fails the job, posts a failing status and sends the PR to the owner.

## Non-goals
- No change to the CI `claude-review` workflow, its policy loader rules beyond accepting the new keys, or the T2 list.
- No change to resume, gc, cargo, the chief write guard or `review.yml` triggers (other changes own those).
- No move of the scope code or the sandbox code out of `team-lib.sh` in this change.
- No merge automation: an agent still runs `land.sh check` and the merge itself, and never labels or merges a floor PR.

## Impact
- PRs 2 and 3 create the gate, so both are owner-merge. PR 1 touches `bin/team-lib.sh`, a guard path today, so it is owner-merge too.
- The owner sets the repo variable `SECURITY_JUDGE_MODEL` and adds `security-judge` as a required check in the ruleset; until the variable is set the judge fails closed and engine PRs stay owner-merge.
- No workflow that runs PR code may hold `statuses: write`; a test asserts it, because the judge status is the second vote.
- Installed machines need `dnw-apply` after each merge.
