## 1. Tier rule
- [x] 1.1 Tests first: `tests/workflow_diff_test.sh` (`--bump` positive and each negative) and `tests/land_dependabot_test.sh` (author, commit author, local action, gate action, name changed, extra change, other files keep their tier)
- [x] 1.2 `workflow_diff.py --bump` and the exemption in `claude/skills/land/land.sh`
- [x] 1.3 `claude/skills/land/SKILL.md`, `docs/skills.md`

## 2. team-deps
- [x] 2.1 Tests first: `tests/team_deps_test.sh` with gh, claude, land.sh and review-pass stubbed (skip reasons, PASS, BLOCK, dry run)
- [x] 2.2 `bin/team-deps`

## 3. Schedule and docs
- [x] 3.1 `examples/team/systemd/dnw-team-deps.{service,timer}`, `examples/team/launchd/dev.do-no-work.team-deps.plist`
- [x] 3.2 README, `docs/team.md`, `docs/scripts.md`, `docs/REFERENCE.md`, `docs/config.md`
- [x] 3.3 `changelog.d/chore-275.md`
- [x] 3.4 `openspec validate chore-275-dependabot-autoland --strict`, `openspec validate --all --strict`, targeted suites, `pr-size local`
