## 1. Guard
- [x] 1.1 Tests first in `tests/team_chief_flags_test.sh`: the commands the chief card prescribes as must-allow cases, and the flag forms as must-deny cases; 271 cases failed on the old guard
- [x] 1.2 Flag tables and the pflag-style reader for `gh` in `claude/hooks/team-chief-write-guard.sh`
- [x] 1.3 `gh api` endpoint, header and method checks
- [x] 1.4 `git` read-flag allowlist and path-argument check
- [x] 1.5 `tests/team_knowledge_test.sh` and `tests/team_mechanic_test.sh` pass unchanged
- [x] 1.6 Each new branch mutated with a failing case for it; the suite passes on bash 3.2 (`tests/portability_test.sh` clean)

## 2. Docs
- [x] 2.1 `changelog.d/fix-142.md`
