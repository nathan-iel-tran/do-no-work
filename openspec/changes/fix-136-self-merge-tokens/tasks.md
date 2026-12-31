## 1. Gate
- [x] 1.1 Tests first in `tests/self_merge_tokens_test.sh`: the 7 bypass variants plus the plain merge, with a fake `gh`
- [x] 1.2 Read the merge from shell words in `claude/hooks/gate-self-merge.sh` (push-guard loaded read-only), fail closed on unresolved words
- [x] 1.3 Generated table in `tests/self_merge_tokens_test.sh` (about 230 commands) compares the hook from main (kept as `tests/fixtures/gate-self-merge-before-fix-136.sh`) with the new one: only bypass variants and a merge fed to a shell on stdin may differ
- [x] 1.4 Drop the settings `if`, doctor warns on a stale one
- [x] 1.5 Plain-bash quick exit, same decisions with and without it over the quick-exit corpus and every table bypass or stdin row

## 2. Docs
- [x] 2.1 `changelog.d/fix-136.md`
- [x] 2.2 `docs/hooks.md` row and card, `docs/scripts.md` doctor card
