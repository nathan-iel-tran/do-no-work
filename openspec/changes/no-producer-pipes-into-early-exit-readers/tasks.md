## 1. Test first
- [x] 1.1 `tests/review_eval_test.sh`: load a padded workflow larger than 256 KiB; confirm it fails on main with `printf: write error: Broken pipe`.

## 2. Fix
- [x] 2.1 `scripts/review-eval/lib/reviewer.sh`: here-strings for every awk reader and the `{{EXPR:` check.
- [x] 2.2 Other pipes into early-exit readers under `pipefail` in `scripts/`, `bin/` and `claude/hooks/`.
- [x] 2.3 `tests/review_test.sh`: fake `gh` drains stdin for `pr comment` and `pr edit`.

## 3. Guard hooks
- [x] 3.1 Tests with `ulimit -f` (no temp file) for `block-secrets`, `protect-lint-config`, `gate-self-merge`, and a large workflow through the fake `gh` for `post-pr-create`.
- [x] 3.2 Drain pipes with `grep_drain`; fail closed on grep errors.

## 4. Close out
- [x] 4.1 `changelog.d/fix-45.md`.
- [x] 4.2 `./tests/run-all.sh`, `shellcheck -S warning`, `openspec validate --all --strict`.
