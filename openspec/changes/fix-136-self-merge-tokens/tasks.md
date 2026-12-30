## 1. Gate
- [x] 1.1 Tests first in `tests/self_merge_tokens_test.sh`: the 7 bypass variants plus the plain merge, with a fake `gh`
- [x] 1.2 Read the merge from shell words in `claude/hooks/gate-self-merge.sh` (push-guard loaded read-only), fail closed on unresolved words
- [x] 1.3 Corpus diff of the old and new hook over at least 200 commands
- [x] 1.4 Drop the settings `if`, doctor warns on a stale one
- [x] 1.5 Plain-bash quick exit, same decisions with and without it over the corpus

## 2. Docs
- [x] 2.1 `changelog.d/fix-136.md`
- [x] 2.2 `docs/hooks.md` row and card
