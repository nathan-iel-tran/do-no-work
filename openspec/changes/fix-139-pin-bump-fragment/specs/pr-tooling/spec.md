## ADDED Requirements

### Requirement: Review pin bump changelog fragments
When the default branch of a repo `review-pin-bump` targets has a `changelog.d/` directory, the tool SHALL record its changelog line as a new file `changelog.d/chore-N.md` holding the one line `` `claude-review` caller pinned to do-no-work <short>. `` (no ID), SHALL NOT write `CHANGELOG.md`, and SHALL title the commit and PR `[chore-N] ci: bump claude-review to do-no-work <short>`. N SHALL be one above the highest `chore-N` found in the repo's `CHANGELOG.md` (when it has one), in the fragments of its default branch, and in the fragments added by its other open PRs. Refreshing an open pin PR SHALL keep the fragment already on the pin branch for this short SHA and its number, and SHALL NOT add a second fragment. When the pin branch already carries a `CHANGELOG.md` that differs from the default branch's, the tool SHALL restore the default branch's content and reuse that branch's `chore-N`. A repo without `changelog.d/` SHALL be handled as before. For a repo with `changelog.d/` this requirement SHALL replace the `CHANGELOG.md` clause of "Review pin bump gates" (change fix-21-pin-bump-gates).

#### Scenario: Fragment repo
- **WHEN** the default branch has `changelog.d/chore-7.md` and the CHANGELOG's highest ID is `chore-6`
- **THEN** the tool adds `changelog.d/chore-8.md`, makes no write to `CHANGELOG.md`, and titles the PR `[chore-8] ...`

#### Scenario: Fragment of another open PR
- **WHEN** an open PR of the repo adds `changelog.d/chore-8.md` and the default branch tops out at `chore-7`
- **THEN** the tool uses `chore-9`

#### Scenario: Refresh keeps the number
- **WHEN** the pin branch already holds `changelog.d/chore-8.md` with this short SHA's line and the caller needs an update
- **THEN** the caller is rewritten, no fragment is written, and the PR is titled `[chore-8] ...`

#### Scenario: Pin PR opened with a CHANGELOG.md edit
- **WHEN** the pin branch's `CHANGELOG.md` holds this short SHA's `chore-9` line and the repo has `changelog.d/`
- **THEN** `CHANGELOG.md` on the branch is restored to the default branch's content and the fragment is `changelog.d/chore-9.md`

#### Scenario: No changelog.d
- **WHEN** the repo has no `changelog.d/` directory
- **THEN** the CHANGELOG.md behaviour is unchanged
