## ADDED Requirements

### Requirement: Review pin bump changelog fragments
When the default branch of a repo `review-pin-bump` targets has a `changelog.d/` directory, the tool SHALL record its changelog line as a new file `changelog.d/chore-N.md` holding the one line `` `claude-review` caller pinned to do-no-work <short>. `` (no ID), SHALL NOT write `CHANGELOG.md` on any branch, and SHALL title the commit and PR `[chore-N] ci: bump claude-review to do-no-work <short>`. The PR body SHALL say it adds the changelog fragment and SHALL name the fragment, not `CHANGELOG.md`, in its checklist. A new N SHALL be one above the highest `chore-N` found in the repo's `CHANGELOG.md` (when it has one), in the fragments of its default branch, and in the fragments added by its other open PRs. Refreshing an open pin PR SHALL keep the `chore-N` fragment its branch adds and SHALL NOT add a second fragment, provided that N is not a fragment on the default branch, not an ID in the default branch's `CHANGELOG.md` and not a fragment another open PR adds. When the open-PR list returns 100 PRs, an open PR lists 100 files, or the `changelog.d/` listing returns 1000 entries (the most the API returns, so the IDs in use cannot all be read), the repo SHALL fail without a write and the reason SHALL be printed. A repo without `changelog.d/` SHALL be handled as before, and its open-PR list call SHALL NOT ask for the files. For a repo with `changelog.d/` this requirement SHALL replace these parts of "Review pin bump gates" (change fix-21-pin-bump-gates): the `CHANGELOG.md` clause (one line added to `CHANGELOG.md`, with N taken from that file alone); "without a CHANGELOG the prefix SHALL be `[NO-TICKET]`" (a fragment repo gets `[chore-N]` with or without a `CHANGELOG.md`); "SHALL NOT add a second CHANGELOG line" (no second fragment is added); its scenarios "CHANGELOG entry", "No CHANGELOG" and "Idempotent refresh"; and the write in its scenario "Large CHANGELOG" (the file is still read with the raw media type, never written).

#### Scenario: Fragment repo
- **WHEN** the default branch has `changelog.d/chore-7.md` and the CHANGELOG's highest ID is `chore-6`
- **THEN** the tool adds `changelog.d/chore-8.md`, makes no write to `CHANGELOG.md`, and titles the PR `[chore-8] ...`

#### Scenario: Fragment of another open PR
- **WHEN** an open PR of the repo adds `changelog.d/chore-8.md` and the default branch tops out at `chore-7`
- **THEN** the tool uses `chore-9`

#### Scenario: Refresh keeps the number
- **WHEN** the pin branch adds `changelog.d/chore-8.md`, `chore-8` is taken nowhere else, and the caller needs an update
- **THEN** the caller is rewritten, no fragment is written, and the PR is titled `[chore-8] ...`

#### Scenario: Listing limit reached
- **WHEN** the repo has `changelog.d/` and 100 open PRs, or an open PR with 100 files, or 1000 entries in `changelog.d/`
- **THEN** the repo fails, the reason is printed and nothing is written

#### Scenario: No changelog.d
- **WHEN** the repo has no `changelog.d/` directory
- **THEN** the CHANGELOG.md behaviour is unchanged and the open-PR list is read without the files

### Requirement: Review pin bump supersedes an unusable pin branch
In a repo with `changelog.d/`, `review-pin-bump` SHALL treat an existing pin branch as superseded when its changes since it forked from the default branch include `CHANGELOG.md`, or when a `chore-N` fragment it adds is also a fragment on the default branch, an ID in the default branch's `CHANGELOG.md` or a fragment another open PR adds. The tool SHALL make no write to a superseded branch and SHALL NOT edit or close its PR. It SHALL print `superseded=<PR URL, or the branch name when it has no open PR> (<reason>)` and SHALL do the bump on the next branch name in the series `NO-TICKET-review-pin-<short>`, `NO-TICKET-review-pin-<short>-2`, `NO-TICKET-review-pin-<short>-3`, ..., that does not exist or is not superseded, with a newly allocated N when that branch adds no fragment. A superseded branch's open PR SHALL also appear as `stale-pr=<url>`. When the changes of an existing pin branch cannot be read, or the read returns 300 files (the most the API returns), the repo SHALL fail without a write. For a repo with `changelog.d/` this requirement SHALL replace these parts of "Review pin bump" (change review-pin-bump): in its scenario "Bump", the fixed branch name `NO-TICKET-review-pin-<short>` and "no other file is written" (the branch is the first usable name in the series and the fragment is written too); in its scenario "Existing PR", "the deterministic branch's PR" (the PR refreshed is that of the first usable branch in the series) and "for a different short" (a superseded PR of the same short is reported as `stale-pr=<url>` as well); and the statement in that change's design that `NO-TICKET-review-pin-<short>` is deterministic, so a rerun finds its own branch and PR (a rerun finds the first usable branch in the series).

#### Scenario: Pin PR opened with a CHANGELOG.md edit
- **WHEN** the default branch has `changelog.d/chore-7.md`, and the open PR of `NO-TICKET-review-pin-<short>` changes `CHANGELOG.md`
- **THEN** nothing is written to that branch or its PR, `superseded=<its URL> (edits CHANGELOG.md)` is printed, and a PR is opened from `NO-TICKET-review-pin-<short>-2` with `changelog.d/chore-8.md`

#### Scenario: Fragment number taken since the pin PR opened
- **WHEN** the pin branch adds `changelog.d/chore-8.md` and the default branch now also has `changelog.d/chore-8.md`
- **THEN** the branch is superseded and the bump goes to `NO-TICKET-review-pin-<short>-2` with `changelog.d/chore-9.md`

#### Scenario: Second run after a supersede
- **WHEN** `NO-TICKET-review-pin-<short>` is superseded and `NO-TICKET-review-pin-<short>-2` already carries the bump and its fragment
- **THEN** the tool makes no write and reports the `-2` PR as open

#### Scenario: Pin branch with 300 changed files
- **WHEN** the read of an existing pin branch's changes returns 300 files
- **THEN** the repo fails, the reason is printed and nothing is written

### Requirement: Review pin bump branch lookup failures
In every repo, with or without `changelog.d/`, `review-pin-bump` SHALL take a pin branch as absent only when its lookup answers HTTP 404. When the lookup fails with anything else the repo SHALL fail without a write (result `fragment` in a repo with `changelog.d/`, else `branch`), the error SHALL be printed, and no branch SHALL be created. Each pin branch SHALL be looked up once per repo and run, and that one answer SHALL decide both whether the supersede check runs and whether the branch is created.

#### Scenario: Server error on the lookup in a fragment repo
- **WHEN** the repo has `changelog.d/`, `NO-TICKET-review-pin-<short>` edits `CHANGELOG.md`, and the branch lookup answers HTTP 502
- **THEN** the repo fails with `fragment` and nothing is written to that branch, its PR or any other branch

#### Scenario: Server error on the lookup in a CHANGELOG repo
- **WHEN** the repo has no `changelog.d/` and the branch lookup answers HTTP 502
- **THEN** the repo fails with `branch` and nothing is written
