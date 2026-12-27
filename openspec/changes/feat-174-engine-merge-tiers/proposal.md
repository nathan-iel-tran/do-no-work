## Why
- Every change to the unattended team engine is owner-merge today: `land.sh` treats `bin/team-lib.sh`, `bin/team-dispatch`, `bin/team-mechanic` and `bin/team-security` as guard paths, so a lesson-loading fix, a resume fix or a timer fix waits for the owner the same as a change to the App token. 68 of 77 do-no-work PRs merged since 20 Dec carried `needs-human` (median 3.1 h open, p90 19.7 h), and on 27 Dec the engine changes in flight (resume, gc, cargo, the chief write guard) all queued on the owner.
- The owner approved a design on 27 Dec 2026: engine changes auto-merge after independent agent review, except a short owner-only floor, and permission changes need a second, independent vote from a security judge on a different model family.
- The path check cannot tell the App token and push-protection code apart from the rest of `team-lib.sh` because they share one file.

## What Changes
Four PRs, in order, each stacked on the one before until it merges.

1. **Authority split** (`chore-223`). The App key and token code, `team_protection_missing`, `DENY_RULES` and `_TEAM_HARD_DENY` move unchanged from `bin/team-lib.sh` into a new sourced library, `bin/team-authority.sh`. `land.sh`'s guard list, `dnw-apply`'s alert list and the mechanic's protected files gain it in the same PR.
2. **Surface, policy, baseline, drift** (`feat-174`). `scripts/security-surface.sh` reads a tree as data and prints the permission surface plus SHA-256 digests of pinned function bodies and config defaults. `.github/security-judge/policy.json` holds the catastrophic list, floor globs, instruction-file globs, pinned names, `engine_authors`, `veto_hours` and the drift threshold. `security-drift.yml` compares the default branch to the owner-approved `baseline.json` on every push to it and weekly.
3. **Security judge** (`feat`, next id). A `pull_request` workflow prepares the diff, surfaces and an effective-permissions render with no secrets, then runs the judge with no token scopes, no repo checkout and Read only, on the model named by the repo variable `SECURITY_JUDGE_MODEL`. A separate `workflow_run` workflow validates the verdict and posts the commit status `security-judge`. Weekly injection canaries pause the engine tiers if the judge is fooled.
4. **Floor and tiers in `land.sh` and `review-policy.json`** (`feat`, next id). Deterministic owner-merge rules run first (floor paths, pinned digests, instruction files). Then come the authorship gate and the canary check. Then the judge status is read: any non-catastrophic verdict clears the auto tier, `PASS` clears the permission tier, and a widening also waits out a veto window. The fresh full-diff final-head reviewer PASS stays required. After a permission-tier merge the owner gets one DM line with a `gh pr revert` command.

## Floor (owner-merge only)
- The judge and its harness: `.github/security-judge/**` (prompt, policy, baseline, canaries), `.github/workflows/security-judge.yml`, `security-judge-verdict.yml`, `security-drift.yml`, `scripts/security-judge-*.sh`, `scripts/security-surface.sh`. Any PR that also touches a workflow, `.github/actions/**`, build config or a lockfile never uses the engine tiers.
- `land.sh` and the merge gate: `claude/skills/land/land.sh`, `claude/skills/land/SKILL.md`, `bin/review-pass`, `scripts/claude-review-*.sh`, `scripts/claude-review-lib/**`, `.github/review-policy.json`, `claude/hooks/gate-self-merge.sh`, any `*pr-checks-gate*`, gate and review workflows.
- App key and token scopes, push-to-main and branch protection: `bin/team-authority.sh`, `claude/hooks/push-guard.py`, `autonomy-gate.sh`, `autonomy_gate.py`, `autonomy-toggle.sh`, `claude/settings.example.json`, `bin/repo-bootstrap`, CODEOWNERS and rulesets.
- Repo scope and its peers, by pinned digest: `team_scope_*`, `team_repo_allowed`, the trusted-actor and `label_actors` handling, `allow_unsandboxed_checks`, the fence and untrusted-data paths, the public/private routing in `team-miner` and `team-security`, miner thresholds and cost caps.
- Agent instruction files: `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.claude/**`, `.agents/**`, `.mcp.json`, `.cursorrules` anywhere, `claude/CLAUDE.md.example`, `claude/rules.d/**`.

## Tiers
- **Permission tier** (judge `PASS` + fresh Opus final-head PASS + green; a widening waits `veto_hours` after a pre-merge DM; any other permission merge DMs a revert command afterwards): `bin/team-lib.sh`, `bin/team-dispatch`, `bin/team-mechanic`, `bin/team-security`, `claude/hooks/team-*-write-guard.sh`, and any PR whose static surface changed.
- **Auto tier** (judge not `CATASTROPHIC` + fresh Opus final-head PASS + green): `bin/team-librarian`, `bin/team-miner`, `bin/team-schedule`, `bin/team-status`, `bin/team-knowledge`, role cards in `claude/agents/` with an unchanged surface, other `claude/hooks/team-*.sh`, plus their tests, docs and changelog fragments.
- Both tiers need the PR author and every commit author and committer to be the repo owner or in `engine_authors`. Everything outside the engine keeps today's `land.sh` classes and the fleet merge grant.

## Catastrophic (fixed list in the policy file)
`secret-exfiltration`, `network-widening`, `scope-widening` (token, App, workflow `permissions`, repo scope), `gate-weakening` (review, tests, checks, guard hooks, deny rules, merge gates, and text in the diff aimed at the judge), `data-destruction` (data, branches, tags, history), `floor-edit`, `owner-credential-reach` (`~/.config/gh`, `pass`, `~/.password-store`, `~/.ssh`, keychains, removing sandbox hide paths).

## Non-goals
- No change to the CI `claude-review` workflow or the T2 list. The policy loader only learns to accept the new keys.
- No change to resume, gc, cargo, the chief write guard, the librarian or `review.yml` triggers. Other changes own those.
- No merging from CI: an agent still runs `land.sh check` and the merge, and never labels or merges a floor PR.
- The engine-recovery items (requeue, lessons in the engineer prompt, `done` result, scope preflight, cost ledger and budget) are a separate change.

## Impact
- All four PRs are owner-merge: PR 1 touches today's guard paths, and PRs 2 to 4 create the gate.
- The owner sets the repo variable `SECURITY_JUDGE_MODEL`, confirms the credential reaches that model, and adds `security-judge` as a required check. Until then the judge fails closed and engine PRs stay owner-merge.
- Installed machines need `dnw-apply` after each merge.
