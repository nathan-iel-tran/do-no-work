## ADDED Requirements

### Requirement: Wide merge grant in land check
`land.sh check` and `land.sh classify` SHALL answer class `allow` for every path that is not class guard, workflow or sensitive and not a plain-workflow, build-config or test path, so app code, documentation, agent cards, skills, commands and team-engine scripts land. The built-in guard list SHALL keep guard hooks (every file under `claude/hooks/` or a top-level `hooks/` except `team-chief-context.sh`, `team-context-budget.sh` and `compact-reinject.sh`), `claude/rules.d/`, the top-level `home/` dotfiles, settings and deny-rule files, push-guard and autonomy gates, merge-gate code, `bin/team-lib.sh`, `bin/team-security`, `bin/repo-bootstrap`, `bin/review-*`, `bin/dnw-apply`, `bin/callrec`, branch-protection and ruleset files, the installers (`install.sh`, `install.ps1`, `overlay-lib.sh`, `install-manifest.sh`), data-deleting schema paths (`migrations/`, `alembic/versions/`, `db/migrate/`, `*.sql`), and any name containing `allowlist`, `allow-list`, `allow_list`, `egress` or `firewall`. `bin/team-dispatch`, `bin/team-mechanic` and the other `bin/team-*` scripts, and `claude/commands/`, SHALL be class allow.

#### Scenario: Team engine script lands
- **WHEN** the PR changes `bin/team-dispatch` (do-no-work #220), `claude/hooks/team-chief-context.sh` or `scripts/cloudflare-purge.sh`
- **THEN** the last line is `READY` with a passing full-scope verdict on the head

#### Scenario: Guard hook stays owner merge
- **WHEN** the PR changes `claude/hooks/push-guard.py`, `claude/hooks/worktree-guard.sh` or `claude/hooks/block-secrets.sh`
- **THEN** the last line is `OWNER-MERGE`

### Requirement: Routing-only review failure
`land.sh check` SHALL NOT count a failed `claude-review / review` check as red when `--verdict` names a passing `Review scope: full` verdict for the exact head and every failure-level annotation of that check run is either `Process completed with exit code 1.` or `not auto-approved, labelled needs-human: <codes>` where each code is `t2`, `review_config`, `human_floor`, `unseen` or `size`. A check whose annotations cannot be read, hold any other message, or list another code (`important`, `outside_diff`, `exec_log`, `error`) SHALL stay red, and every other red or pending check SHALL still refuse.

#### Scenario: Routing outcome with a PASS
- **WHEN** `claude-review / review` failed with `not auto-approved, labelled needs-human: t2` and the verdict is a full PASS on the head
- **THEN** the last line is `READY <sha>`

#### Scenario: Routing outcome without a PASS
- **WHEN** the same check failed the same way and no verdict is given
- **THEN** the check is `red: claude-review / review (failure)`

#### Scenario: Real finding stays red
- **WHEN** the annotation lists `t2, important` (do-no-work #192 and #221)
- **THEN** the check is `red: claude-review / review (failure)` even with a PASS
