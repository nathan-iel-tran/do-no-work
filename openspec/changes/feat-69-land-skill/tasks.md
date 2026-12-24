## 1. Tests first
- [x] 1.1 `tests/land_test.sh` with a fake `gh`: ready via CI `REVIEWED`, needs review, verdict PASS on head, verdict on another head, verdict BLOCK, red, pending, cancelled-but-superseded, no checks, draft, blocked merge state, owner-only path, renamed-from owner-only path, owner-only branch, repo policy `owner_only`, merge queue omits `--squash`, do-no-work `needs-human` adds `review-pass`, `check` never writes, `after` waits and runs `dnw-apply`, `after` reports a dequeue
## 2. Code
- [x] 2.1 `claude/skills/land/land.sh` (`check`, `after`)
- [x] 2.2 `claude/skills/land/SKILL.md`
- [x] 2.3 `claude/skills/land/evals/`: three skill-creator cases (CI REVIEWED in a merge queue, owner-only workflow, needs-human with a fresh reviewer) on a fake `gh`, run with and without the skill
## 3. Docs
- [x] 3.1 `docs/skills.md` card, `docs/REFERENCE.md` row
- [x] 3.2 `changelog.d/feat-69.md`
