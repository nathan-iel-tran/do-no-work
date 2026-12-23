## 1. Review refresh rule
Files: `tests/hooks_test.sh`, `claude/hooks/post-pr-create.sh`.
- [x] 1.1 Tests: CI and unknown messages carry the three refresh cases; the no-CI message does not
- [x] 1.2 Hook text

## 2. Fast pre-push hook
Files: `tests/prepush_fast_test.sh`, `scripts/prepush-fast.sh`, `.pre-commit-config.yaml`.
- [x] 2.1 Tests: pass, failing suite named with output, syntax error, missing suite, GIT_DIR cleared, hook wired at pre-push
- [x] 2.2 Script and hook entry
- [x] 2.3 Measure the wall time on a real run and record it in the PR

## 3. Skill rules
Files: `claude/skills/autobuild/SKILL.md`.
- [x] 3.1 Refresh cases, one push per round, red head gets a fix

- [x] 3.2 `tests/autobuild_rules_test.sh` pins the skill text

## 4. Docs
Files: `docs/hooks.md`, `docs/skills.md`, `docs/config.md`, `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-62.md`.
- [x] 4.1 Card pages, catalogue and changelog fragment
- [x] 4.2 `openspec validate --all --strict`, targeted suites, public-safety, changelog check
