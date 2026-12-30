## 1. Tests first

- [x] 1.1 `tests/pr_preflight_test.sh`: each check passing and failing, a docs-only change under 50 code lines, an archive move, a missing `openspec` binary, a non-executable new script, a new `bin/` command missing from `README.md`, `--base` and `-C`

## 2. Code

- [x] 2.1 `bin/pr-preflight`
- [x] 2.2 `README.md`, `changelog.d/feat-197.md`
- [x] 2.3 `docs/REFERENCE.md` row and `docs/scripts.md` card, checked by `tests/pr_preflight_test.sh`

## 3. Follow-ups (not in this change)

- [ ] 3.1 `claude/agents/implementer.md` runs `pr-preflight` before the first review (after feat-180 and feat-195 land)
