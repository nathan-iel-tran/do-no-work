## Why
fix-139 (issue 314). `review-pin-bump` writes its changelog line into `CHANGELOG.md` and numbers it from `CHANGELOG.md` alone. Fleet repos now keep one `changelog.d/<type-N>.md` fragment per PR and their CI fails any PR that edits `CHANGELOG.md`, so every pin PR there is red. The number can also equal an ID that exists only as an unreleased fragment or as a fragment in another open PR.

## What Changes
- When the target repo's default branch has a `changelog.d/` directory, the tool adds `changelog.d/chore-N.md` (one line, no ID) and never touches `CHANGELOG.md`.
- N is one above the highest `chore-N` among `CHANGELOG.md`, the fragments on the default branch and the fragments that other open PRs add.
- Refreshing an open pin PR keeps the fragment its branch adds and its number, as long as that number is still free on the default branch (fragments and `CHANGELOG.md`) and among other open PRs.
- A pin branch that edits `CHANGELOG.md` (opened by the old tool), adds more than one `chore-N` fragment, or whose fragment number has since been taken is superseded: the tool writes nothing to it, leaves its PR open and names it as `superseded=...`. The tool never closes a PR.
- The pin branch is chosen from the open PRs whose head is in the series `NO-TICKET-review-pin-<short>`, `-2`, `-3`, ...: the usable one with the highest suffix is refreshed. With none, the bump goes to the first name with no open PR whose branch is absent or usable, with a newly allocated fragment when the branch adds none. Closing a superseded PR and deleting its branch therefore does not make the next run open a second PR (see design.md).
- A pin-branch lookup that fails with anything but a 404 fails the repo with no write, in every repo; before, any failure counted as "no such branch".
- In a `changelog.d/` repo the tool fails the repo when a listing is at the most the API returns (100 open PRs, 100 files in an open PR, 1000 `changelog.d/` entries, 300 changed files on a pin branch), because the IDs in use could not all be read.
- IDs are read as decimal numbers in every repo: a zero-padded `chore-09` used to be read as octal by the shell, which failed or gave a number already in use.
- Repos without `changelog.d/` otherwise behave exactly as before (CHANGELOG.md entry, or `[NO-TICKET]` when there is no CHANGELOG).

## Non-goals
- No change to how the pin lines or the owner are rewritten. Stale-PR reporting is unchanged; a superseded pin PR is listed there too.
- The tool does not repair, rename or delete anything on a superseded branch; the owner closes its PR.
- Branch names such as `chore-N-slug` are not counted (the tool reads the target repo through the API, not a clone).

## Impact
- Touches no guard hook and no deny rule. `bin/review-*` is in the veto tier of `land.sh`.
- Specs: `pr-tooling` gains "Review pin bump changelog fragments", "Review pin bump supersedes an unusable pin branch" and "Review pin bump branch lookup failures".
- Design: `design.md` (how the pin branch is chosen, and every branch / PR / number state).
- Code: `bin/review-pin-bump`, `tests/review_pin_bump_test.sh`, `docs/scripts.md` (the review-pin-bump lines), `docs/operations.md` (one line), `changelog.d/fix-139.md`.
