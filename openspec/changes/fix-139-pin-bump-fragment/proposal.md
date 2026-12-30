## Why
fix-139 (issue 314). `review-pin-bump` writes its changelog line into `CHANGELOG.md` and numbers it from `CHANGELOG.md` alone. Fleet repos now keep one `changelog.d/<type-N>.md` fragment per PR and their CI fails any PR that edits `CHANGELOG.md`, so every pin PR there is red. The number can also equal an ID that exists only as an unreleased fragment or as a fragment in another open PR.

## What Changes
- When the target repo's default branch has a `changelog.d/` directory, the tool adds `changelog.d/chore-N.md` (one line, no ID) and never touches `CHANGELOG.md`.
- N is one above the highest `chore-N` among `CHANGELOG.md`, the fragments on the default branch and the fragments that other open PRs add.
- Refreshing an open pin PR keeps its fragment and number: the fragment on the pin branch holding this short SHA's entry is reused, never duplicated or renumbered.
- Repos without `changelog.d/` behave exactly as before (CHANGELOG.md entry, or `[NO-TICKET]` when there is no CHANGELOG).

## Non-goals
- No change to how the pin lines or the owner are rewritten, or to stale-PR reporting.
- Branch names such as `chore-N-slug` are not counted (the tool reads the target repo through the API, not a clone).

## Impact
- Touches no guard hook and no deny rule. `bin/review-*` is in the veto tier of `land.sh`.
- Specs: `pr-tooling` gains "Review pin bump changelog fragments".
- Code: `bin/review-pin-bump`, `tests/review_pin_bump_test.sh`, `docs/scripts.md` (the review-pin-bump lines), `changelog.d/fix-139.md`.
