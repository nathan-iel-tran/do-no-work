## How to work this change
- Test first for every group. Bash 3.2 and BSD tools, `#!/bin/bash`, no comments, functions of 50 lines or fewer, complexity 10 or less. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR`, `TEAM_STATE_DIR` with fake `gh`, `claude`, `gitleaks`, `osv-scanner`, `semgrep`; never the real home or the network.
- Do not touch `tests/run-all.sh`, `.github/workflows/*` or the guard hooks.

## 1. Config and agent
- [x] 1.1 Tests: `security` defaults, strict checks (unknown key, wrong types, bad weekday, bad report_dir, bad semgrep_rules, history_commits bounds)
- [x] 1.2 Tests: `security` agent card (Read, Grep, Glob only, untrusted repo, JSON shape, finding keys, checklist)
- [x] 1.3 Implement the config tables in `bin/team-lib.sh` and write `claude/agents/security.md`

## 2. Auditor core
- [x] 2.1 Fake `gh`, `claude`, scanners; fixture repos built with real git
- [x] 2.2 Tests: scope (engine, config repo, denied, archived and out-of-topic never cloned), usage errors, `--dry-run`
- [x] 2.3 Tests: scanners (missing reported not failed, gitleaks tree and history, osv, semgrep only with a ruleset, a failing scanner is an error, secrets never quoted)
- [x] 2.4 Tests: model pass (argv and cwd, no collected text in the prompt, `.claude` and `CLAUDE.md` neutralised, malformed JSON variants reported, scanner findings survive)
- [x] 2.5 Implement scope, clone, scanners, model pass and validator

## 3. Reporting
- [x] 3.1 Tests: fingerprint and dedupe (second run reports nothing, a new finding comments on the open class issue, ledger lost recovered from the open issue)
- [x] 3.2 Tests: disclosure (public repo never gets an issue or comment, report in the config repo, withheld when it is not private, DM counts only; private issue has `security` and never `ready`, neutralised text; DM on high)
- [x] 3.3 Implement the ledger, issue and comment filing, report, DM and run record

## 4. Status and schedule
- [x] 4.1 Tests: `team-status` security line; `team-schedule` security units when enabled and none when off, retire when disabled
- [x] 4.2 Implement both

## 5. Docs and checks
- [x] 5.1 `docs/team.md`, `docs/scripts.md`, `docs/skills.md`, `docs/config.md`, `docs/REFERENCE.md`, `docs/install.md`, README, `examples/team/config.json`, `changelog.d/feat-51.md`, `TODO.md`, `PLAN.md`
- [x] 5.2 Full suite, shellcheck, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, `openspec validate feat-51-security-auditor --strict`
