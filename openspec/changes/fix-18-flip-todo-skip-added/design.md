## Context
The merge happens before the hook runs, so `TODO.md` in the working tree already contains the PR's added lines when the script reads it. The only record of which lines are new is the PR diff.

## Decisions
- **Source of truth.** `gh pr diff <N>` works for merged PRs. The root `TODO.md` section of the diff is scanned for lines starting `+- [ ]`.
- **Comparison.** Both sides are reduced to the text after the checkbox. A working-tree line is skipped when its reduced text equals an added line. A PR that edits an existing line therefore leaves it open: the conservative outcome.
- **Failure.** A failed `gh pr diff` logs the reason and exits 0 with no write. Silent fallback to ticking everything is exactly the bug.
- **Portability.** No `grep -P`, no `\b`. IDs are split from the title by turning non-ID characters into spaces and matching each word with `[[:alpha:]]` ERE; TODO matching uses explicit boundary classes in awk. The remaining `-P` uses in the repo are in other files, listed by `tests/portability_test.sh`.
