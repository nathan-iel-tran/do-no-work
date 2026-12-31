## 1. Tests first
- [x] 1.1 `tests/review_pin_bump_test.sh`: fragment repo (chore-7 fragment, CHANGELOG at chore-6) gets chore-8 and an untouched CHANGELOG; an open PR's fragment is skipped; refresh keeps fragment and number; dry run plans the fragment write
- [x] 1.2 `tests/review_pin_bump_test.sh`: a pin branch that edits CHANGELOG.md is superseded (no write to it, `-2` branch, new fragment); a pin branch whose fragment number is taken by a base fragment, the base CHANGELOG or another open PR is superseded; a second run reuses `-2`; a failed read of the branch's changes fails the repo
- [x] 1.3 `tests/review_pin_bump_test.sh`: a 502 on the branch lookup fails the repo in both modes with no write; the fragment-mode body says "changelog fragment"; a CHANGELOG repo's `pr list` call has no `files`; 100 open PRs, 100 files in a PR, 1000 `changelog.d` entries and 300 changed files on a pin branch each fail the repo, one below each passes
## 2. Code
- [x] 2.1 `bin/review-pin-bump`: fragment path
- [x] 2.2 `bin/review-pin-bump`: supersede path
- [x] 2.3 `bin/review-pin-bump`: one branch lookup that tells 404 from other errors; fail at the API listing limits
## 3. Docs
- [x] 3.1 `docs/scripts.md` review-pin-bump lines, `docs/operations.md` line
- [x] 3.2 `changelog.d/fix-139.md`
