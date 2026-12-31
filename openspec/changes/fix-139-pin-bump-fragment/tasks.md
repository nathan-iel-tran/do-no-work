## 1. Tests first
- [x] 1.1 `tests/review_pin_bump_test.sh`: fragment repo (chore-7 fragment, CHANGELOG at chore-6) gets chore-8 and an untouched CHANGELOG; an open PR's fragment is skipped; refresh keeps fragment and number; dry run plans the fragment write
- [x] 1.2 `tests/review_pin_bump_test.sh`: a pin branch that edits CHANGELOG.md is superseded (no write to it, `-2` branch, new fragment); a pin branch whose fragment number is taken by a base fragment, the base CHANGELOG or another open PR is superseded; a second run reuses `-2`; a failed read of the branch's changes fails the repo
- [x] 1.3 `tests/review_pin_bump_test.sh`: a 502 on the branch lookup fails the repo in both modes with no write; the fragment-mode body says "changelog fragment"; a CHANGELOG repo's `pr list` call has no `files`; 100 open PRs, 100 files in a PR, 1000 `changelog.d` entries and 300 changed files on a pin branch each fail the repo, one below each passes
- [x] 1.4 `tests/review_pin_bump_test.sh`: the pin branch comes from the open PRs: first branch deleted with `-2` open (complete, stale), both deleted, `-2` PR closed with its branch kept, deleted, or kept with its number taken, a gap in the series, two usable open PRs, `-10` above `-9`, look-alike heads, an open PR whose branch cannot be read, unreadable PR files; two chore fragments; zero-padded IDs; no state carried between repos; `changelog.d` that is a file; branch lookups counted
## 2. Code
- [x] 2.1 `bin/review-pin-bump`: fragment path
- [x] 2.2 `bin/review-pin-bump`: supersede path
- [x] 2.3 `bin/review-pin-bump`: one branch lookup that tells 404 from other errors; fail at the API listing limits
- [x] 2.4 `bin/review-pin-bump`: choose the pin branch from the open PRs of the series, then the first free or usable name; supersede a branch with two chore fragments; compare IDs as numbers
- [x] 2.5 `bin/review-pin-bump` and its test: the next N reads zero-padded IDs as decimal (`chore-09` then `chore-10`, `chore-010` next to `chore-9` then `chore-11`), in fragment and CHANGELOG repos
## 3. Docs
- [x] 3.1 `docs/scripts.md` review-pin-bump lines, `docs/operations.md` line
- [x] 3.2 `changelog.d/fix-139.md`
- [x] 3.3 `design.md`: choosing the pin branch, the supersede state table
