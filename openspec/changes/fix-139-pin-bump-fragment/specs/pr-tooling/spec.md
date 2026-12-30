## ADDED Requirements

### Requirement: Review pin bump changelog fragments
When the default branch of a repo `review-pin-bump` targets has a `changelog.d/` directory, the tool SHALL record its changelog line as a new file `changelog.d/chore-N.md` holding the one line `` `claude-review` caller pinned to do-no-work <short>. `` (no ID), SHALL NOT write `CHANGELOG.md` on any branch, and SHALL title the commit and PR `[chore-N] ci: bump claude-review to do-no-work <short>`. A new N SHALL be one above the highest `chore-N` found in the repo's `CHANGELOG.md` (when it has one), in the fragments of its default branch, and in the fragments added by its other open PRs. Refreshing an open pin PR SHALL keep the `chore-N` fragment its branch adds and SHALL NOT add a second fragment, provided that N is not a fragment on the default branch, not an ID in the default branch's `CHANGELOG.md` and not a fragment another open PR adds. A repo without `changelog.d/` SHALL be handled as before. For a repo with `changelog.d/` this requirement SHALL replace the `CHANGELOG.md` clause of "Review pin bump gates" (change fix-21-pin-bump-gates).

#### Scenario: Fragment repo
- **WHEN** the default branch has `changelog.d/chore-7.md` and the CHANGELOG's highest ID is `chore-6`
- **THEN** the tool adds `changelog.d/chore-8.md`, makes no write to `CHANGELOG.md`, and titles the PR `[chore-8] ...`

#### Scenario: Fragment of another open PR
- **WHEN** an open PR of the repo adds `changelog.d/chore-8.md` and the default branch tops out at `chore-7`
- **THEN** the tool uses `chore-9`

#### Scenario: Refresh keeps the number
- **WHEN** the pin branch adds `changelog.d/chore-8.md`, `chore-8` is taken nowhere else, and the caller needs an update
- **THEN** the caller is rewritten, no fragment is written, and the PR is titled `[chore-8] ...`

#### Scenario: No changelog.d
- **WHEN** the repo has no `changelog.d/` directory
- **THEN** the CHANGELOG.md behaviour is unchanged

### Requirement: Review pin bump supersedes an unusable pin branch
In a repo with `changelog.d/`, `review-pin-bump` SHALL treat an existing pin branch as superseded when its changes since it forked from the default branch include `CHANGELOG.md`, or when a `chore-N` fragment it adds is also a fragment on the default branch, an ID in the default branch's `CHANGELOG.md` or a fragment another open PR adds. The tool SHALL make no write to a superseded branch and SHALL NOT edit or close its PR. It SHALL print `superseded=<PR URL, or the branch name when it has no open PR> (<reason>)` and SHALL do the bump on the next branch name in the series `NO-TICKET-review-pin-<short>`, `NO-TICKET-review-pin-<short>-2`, `NO-TICKET-review-pin-<short>-3`, ..., that does not exist or is not superseded, with a newly allocated N when that branch adds no fragment. A superseded branch's open PR SHALL also appear as `stale-pr=<url>`. When the changes of an existing pin branch cannot be read, the repo SHALL fail without a write.

#### Scenario: Pin PR opened with a CHANGELOG.md edit
- **WHEN** the default branch has `changelog.d/chore-7.md`, and the open PR of `NO-TICKET-review-pin-<short>` changes `CHANGELOG.md`
- **THEN** nothing is written to that branch or its PR, `superseded=<its URL> (edits CHANGELOG.md)` is printed, and a PR is opened from `NO-TICKET-review-pin-<short>-2` with `changelog.d/chore-8.md`

#### Scenario: Fragment number taken since the pin PR opened
- **WHEN** the pin branch adds `changelog.d/chore-8.md` and the default branch now also has `changelog.d/chore-8.md`
- **THEN** the branch is superseded and the bump goes to `NO-TICKET-review-pin-<short>-2` with `changelog.d/chore-9.md`

#### Scenario: Second run after a supersede
- **WHEN** `NO-TICKET-review-pin-<short>` is superseded and `NO-TICKET-review-pin-<short>-2` already carries the bump and its fragment
- **THEN** the tool makes no write and reports the `-2` PR as open
