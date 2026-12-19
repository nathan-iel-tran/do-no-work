## 1. Test first
- [x] 1.1 `tests/review_eval_test.sh`: load a padded workflow larger than 256 KiB; confirm it fails on main with `printf: write error: Broken pipe`.

## 2. Fix
- [x] 2.1 `scripts/review-eval/lib/reviewer.sh`: here-strings for every awk reader and the `{{EXPR:` check.
- [x] 2.2 Other pipes into early-exit readers under `pipefail` in `scripts/`, `bin/` and `claude/hooks/`.
- [x] 2.3 `tests/review_test.sh`: fake `gh` drains stdin for `pr comment` and `pr edit`.

## 3. Close out
- [x] 3.1 `changelog.d/fix-45.md`.
- [x] 3.2 `./tests/run-all.sh`, `shellcheck -S warning`, `openspec validate --all --strict`.
