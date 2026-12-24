## 1. Hook
Files: `tests/comment_check_test.sh`, `scripts/comment-check.sh`, `.pre-commit-config.yaml`.
- [x] 1.1 Tests first: narration comment blocks, clean passes without gh, pushed sha not checkout, one fetch per pin, fetch failure leaves no cache, non-SHA pin, `comments-ok` override, label lookup failure, no PR, no workflow, by-hand run, hook entry
- [x] 1.2 `scripts/comment-check.sh`
- [x] 1.3 `comment-check` entry at the `pre-push` stage in `.pre-commit-config.yaml`

## 2. Docs
Files: `docs/scripts.md`, `docs/REFERENCE.md`, `docs/config.md`, `changelog.d/feat-68.md`.
- [x] 2.1 `docs/scripts.md` card, `docs/REFERENCE.md` row, `docs/config.md` pre-commit row
- [x] 2.2 `changelog.d/feat-68.md`

## 3. Proof
- [x] 3.1 The hook against a real narration comment with the real pinned checker, and against this branch
- [x] 3.2 Independent review of the diff to PASS; full suite; `openspec validate --all --strict`

## 4. Follow-ups, not in this PR
- [ ] 4.1 Touched suites on the Mini before the push: needs a second unprivileged account on the Mini with its own fence and a one-command key (the Mini's setup repository, run by the owner with root), and the touched-suite mapping of the macOS touched-suites change
- [ ] 4.2 `bin/team-dispatch` fetches the same checker through `gh api` with its own hard-coded pin (`COMMENT_CHECK_REF`); have it call `scripts/comment-check.sh`'s fetch so the two pins cannot drift
