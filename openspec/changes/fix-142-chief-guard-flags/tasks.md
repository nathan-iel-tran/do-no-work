## 1. Guard
- [x] 1.1 Tests first in `tests/team_chief_flags_test.sh`: the commands the chief card prescribes as must-allow cases, and the flag forms as must-deny cases; 271 cases failed on the old guard
- [x] 1.2 Flag tables and the pflag-style reader for `gh` in `claude/hooks/team-chief-write-guard.sh`
- [x] 1.3 `gh api` endpoint, header and method checks
- [x] 1.4 `git` read-flag allowlist and path-argument check
- [x] 1.5 `tests/team_mechanic_test.sh` passes unchanged; `tests/team_knowledge_test.sh` passes except the two cases that read without an allowed `-R` (see 1.9)
- [x] 1.6 Each new branch mutated with a failing case for it; the suite passes on bash 3.2 (`tests/portability_test.sh` clean)
- [x] 1.7 Reads and searches need an allowed `-R`, and a `gh api` endpoint an allowed repo
- [x] 1.8 Label allowlist for writes, the `--jq` environment rule, and the size caps (2048 bytes, 64 words, 1 MiB of hook input), timed on bash 5.2 and bash 3.2 in a UTF-8 locale
- [ ] 1.9 Follow-up outside this change's files: update the two read cases in `tests/team_knowledge_test.sh`, the guard card in `docs/hooks.md` and the chief card's bare `gh pr list` / `gh pr view`, and remove the unused `gh` and `git` branches from `bin/team-lib.sh`

## 2. Docs
- [x] 2.1 `changelog.d/fix-142.md`
