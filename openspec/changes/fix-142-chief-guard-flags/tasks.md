## 1. Guard
- [x] 1.1 Tests first in `tests/team_chief_flags_test.sh`: the commands the chief card prescribes as must-allow cases, and the flag forms as must-deny cases; 271 cases failed on the old guard
- [x] 1.2 Flag tables and the pflag-style reader for `gh` in `claude/hooks/team-chief-write-guard.sh`
- [x] 1.3 `gh api` endpoint, header and method checks
- [x] 1.4 `git` read-flag allowlist and path-argument check
- [x] 1.5 `tests/team_mechanic_test.sh` passes unchanged; `tests/team_knowledge_test.sh` passes with its two read cases updated (see 1.9)
- [x] 1.6 Each new branch mutated with a failing case for it; the suite passes on bash 3.2 (`tests/portability_test.sh` clean)
- [x] 1.7 Reads and searches need an allowed `-R`, and a `gh api` endpoint an allowed repo
- [x] 1.8 Label allowlist for writes, the `--jq` environment rule, and the size caps (2048 bytes, 64 words, 1 MiB of hook input), timed on bash 5.2 and bash 3.2 in a UTF-8 locale
- [x] 1.9 The two read cases in `tests/team_knowledge_test.sh` expect a deny, each with the scoped allow beside it
- [ ] 1.10 Follow-up outside this change's files: remove the unused `gh` and `git` branches of `team_knowledge_bash_ok` from `bin/team-lib.sh`

## 2. Docs
- [x] 2.1 `changelog.d/fix-142.md`
- [x] 2.2 `claude/agents/chief.md`: `-R` on every `gh` call, the labels the chief may add and remove, long text in `--body-file`
- [x] 2.3 `docs/hooks.md`: the guard card describes the tables, the repo rule, the label lists and the size caps, and names the new suite
