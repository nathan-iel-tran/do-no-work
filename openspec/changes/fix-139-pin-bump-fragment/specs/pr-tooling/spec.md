## ADDED Requirements

### Requirement: Review pin bump changelog fragments
When the default branch of a repo `review-pin-bump` targets has a `changelog.d/` directory, the tool SHALL record its changelog line as a new file `changelog.d/chore-N.md` holding the one line `` `claude-review` caller pinned to do-no-work <short>. `` (no ID), SHALL NOT write `CHANGELOG.md` on any branch, and SHALL title the commit and PR `[chore-N] ci: bump claude-review to do-no-work <short>`. The PR body SHALL say it adds the changelog fragment and SHALL name the fragment, not `CHANGELOG.md`, in its checklist. A new N SHALL be one above the highest `chore-N` found in the repo's `CHANGELOG.md` (when it has one), in the fragments of its default branch, and in the fragments added by its other open PRs. In every repo, with or without `changelog.d/`, the tool SHALL read each `chore-N` as a decimal number whatever its zero padding (`chore-09` is 9, never an octal number or an error), so the next ID after `chore-09` is `chore-10`. Refreshing an open pin PR SHALL keep the `chore-N` fragment its branch adds and SHALL NOT add a second fragment, provided that N is not a fragment on the default branch, not an ID in the default branch's `CHANGELOG.md` and not a fragment another open PR adds. When the open-PR list returns 100 PRs, an open PR lists 100 files, or the `changelog.d/` listing returns 1000 entries (the most the API returns, so the IDs in use cannot all be read), the repo SHALL fail without a write and the reason SHALL be printed. A repo without `changelog.d/` SHALL be handled as before, and its open-PR list call SHALL NOT ask for the files. For a repo with `changelog.d/` this requirement SHALL replace these parts of "Review pin bump gates" (change fix-21-pin-bump-gates): the `CHANGELOG.md` clause (one line added to `CHANGELOG.md`, with N taken from that file alone); "without a CHANGELOG the prefix SHALL be `[NO-TICKET]`" (a fragment repo gets `[chore-N]` with or without a `CHANGELOG.md`); "SHALL NOT add a second CHANGELOG line" (no second fragment is added); its scenarios "CHANGELOG entry", "No CHANGELOG" and "Idempotent refresh"; and the write in its scenario "Large CHANGELOG" (the file is still read with the raw media type, never written).

#### Scenario: Fragment repo
- **WHEN** the default branch has `changelog.d/chore-7.md` and the CHANGELOG's highest ID is `chore-6`
- **THEN** the tool adds `changelog.d/chore-8.md`, makes no write to `CHANGELOG.md`, and titles the PR `[chore-8] ...`

#### Scenario: Fragment of another open PR
- **WHEN** an open PR of the repo adds `changelog.d/chore-8.md` and the default branch tops out at `chore-7`
- **THEN** the tool uses `chore-9`

#### Scenario: Zero-padded highest ID
- **WHEN** the default branch has `changelog.d/chore-7.md` and `changelog.d/chore-09.md`
- **THEN** the tool adds `changelog.d/chore-10.md` and titles the PR `[chore-10] ...`

#### Scenario: Zero-padded ID in a CHANGELOG repo
- **WHEN** the repo has no `changelog.d/` and the highest ID in `CHANGELOG.md` is `chore-09`
- **THEN** the line added to `CHANGELOG.md` is `chore-10`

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
In a repo with `changelog.d/`, the pin branches of a target are the series `NO-TICKET-review-pin-<short>`, `NO-TICKET-review-pin-<short>-2`, `NO-TICKET-review-pin-<short>-3`, .... `review-pin-bump` SHALL treat an existing pin branch as superseded when its changes since it forked from the default branch include `CHANGELOG.md`, when it adds more than one `chore-N` fragment, or when the `chore-N` fragment it adds has the same number as a fragment on the default branch, an ID in the default branch's `CHANGELOG.md` or a fragment another open PR adds (`chore-08` and `chore-8` are the same number). The tool SHALL make no write to a superseded branch and SHALL NOT edit or close its PR. It SHALL print `superseded=<PR URL, or the branch name when it has no open PR> (<reason>)`.

The tool SHALL choose the pin branch from the open PRs first. Among the open PRs whose head is a name of the series, it SHALL do the bump on the branch of the one with the highest suffix that is not superseded (the unsuffixed name counts as the lowest), whether or not the lower names of the series still exist. Only when no open PR of the series is usable SHALL it take the first name of the series, counting up from the unsuffixed name, that has no open PR and whose branch is either absent (the branch is created from the default branch) or present and not superseded (the branch is reused and a PR is opened from it). The tool reads open PRs only, so a pin PR that was closed or merged counts as no PR. The fragment number SHALL be the one the chosen branch adds, or a newly allocated N when it adds none. Every other open PR whose head starts with `NO-TICKET-review-pin-`, superseded or not, SHALL appear as `stale-pr=<url>`. When the changes of an existing pin branch cannot be read (this includes an open pin PR whose branch is gone), or the read returns 300 files (the most the API returns), the repo SHALL fail without a write.

For a repo with `changelog.d/` this requirement SHALL replace these parts of "Review pin bump" (change review-pin-bump): in its scenario "Bump", the fixed branch name `NO-TICKET-review-pin-<short>` and "no other file is written" (the branch is chosen from the series as above and the fragment is written too); in its scenario "Existing PR", "the deterministic branch's PR" (the PR refreshed is the usable open PR of the series with the highest suffix) and "for a different short" (other open PRs of the same short are reported as `stale-pr=<url>` as well); and the statement in that change's design that `NO-TICKET-review-pin-<short>` is deterministic, so a rerun finds its own branch and PR (a rerun finds the usable open PR of the series).

#### Scenario: Pin PR opened with a CHANGELOG.md edit
- **WHEN** the default branch has `changelog.d/chore-7.md`, and the open PR of `NO-TICKET-review-pin-<short>` changes `CHANGELOG.md`
- **THEN** nothing is written to that branch or its PR, `superseded=<its URL> (edits CHANGELOG.md)` is printed, and a PR is opened from `NO-TICKET-review-pin-<short>-2` with `changelog.d/chore-8.md`

#### Scenario: Fragment number taken since the pin PR opened
- **WHEN** the pin branch adds `changelog.d/chore-8.md` and the default branch now also has `changelog.d/chore-8.md`
- **THEN** the branch is superseded and the bump goes to `NO-TICKET-review-pin-<short>-2` with `changelog.d/chore-9.md`

#### Scenario: Second run after a supersede
- **WHEN** `NO-TICKET-review-pin-<short>` is superseded and the open PR of `NO-TICKET-review-pin-<short>-2` already carries the bump and its fragment
- **THEN** the tool makes no write and reports the `-2` PR as open

#### Scenario: Superseded branch deleted before the second run
- **WHEN** the superseded PR was closed and its branch `NO-TICKET-review-pin-<short>` deleted, and the open PR of `NO-TICKET-review-pin-<short>-2` carries the bump and its fragment
- **THEN** the tool makes no write, creates no branch, opens no PR and reports the `-2` PR as open

#### Scenario: No open pin PR and no pin branch
- **WHEN** no open PR has a head in the series and `NO-TICKET-review-pin-<short>` does not exist
- **THEN** the tool creates `NO-TICKET-review-pin-<short>` and opens one PR from it

#### Scenario: Replacement PR closed, branch kept
- **WHEN** the open PR of `NO-TICKET-review-pin-<short>` is superseded and `NO-TICKET-review-pin-<short>-2` exists with the bump and its fragment but has no open PR
- **THEN** the tool creates no branch, writes nothing to `-2` and opens a PR from `NO-TICKET-review-pin-<short>-2`

#### Scenario: Two usable open pin PRs
- **WHEN** the open PRs of `NO-TICKET-review-pin-<short>` and `NO-TICKET-review-pin-<short>-2` are both usable
- **THEN** the `-2` PR is the pin PR, the other is reported as `stale-pr=<url>` and nothing is printed as superseded

#### Scenario: Pin branch with two chore fragments
- **WHEN** the pin branch adds `changelog.d/chore-8.md` and `changelog.d/chore-9.md`
- **THEN** the branch is superseded and the bump goes to `NO-TICKET-review-pin-<short>-2` with a newly allocated fragment

#### Scenario: Open pin PR whose branch cannot be read
- **WHEN** an open PR has the head `NO-TICKET-review-pin-<short>-2` and the read of that branch's changes fails
- **THEN** the repo fails with `fragment` and nothing is written

#### Scenario: Pin branch with 300 changed files
- **WHEN** the read of an existing pin branch's changes returns 300 files
- **THEN** the repo fails, the reason is printed and nothing is written

### Requirement: Review pin bump branch lookup failures
In every repo, with or without `changelog.d/`, `review-pin-bump` SHALL take a pin branch as absent only when its lookup answers HTTP 404. When the lookup fails with anything else the repo SHALL fail without a write (result `fragment` in a repo with `changelog.d/`, else `branch`), the error SHALL be printed, and no branch SHALL be created. In a repo with `changelog.d/` a pin branch that has an open PR SHALL NOT be looked up (its changes are read instead, and a failed read fails the repo); every other name SHALL be looked up at most once per repo and run, and that one answer SHALL decide both whether the supersede check runs and whether the branch is created.

#### Scenario: Server error on the lookup in a fragment repo
- **WHEN** the repo has `changelog.d/`, the open PR of `NO-TICKET-review-pin-<short>` edits `CHANGELOG.md`, and the lookup of `NO-TICKET-review-pin-<short>-2` answers HTTP 502
- **THEN** the repo fails with `fragment` and nothing is written to either branch or to the PR

#### Scenario: One lookup for a new pin branch
- **WHEN** the repo has `changelog.d/`, no open PR has a head in the series and `NO-TICKET-review-pin-<short>` does not exist
- **THEN** the branches API is called once, for `NO-TICKET-review-pin-<short>`

#### Scenario: Server error on the lookup in a CHANGELOG repo
- **WHEN** the repo has no `changelog.d/` and the branch lookup answers HTTP 502
- **THEN** the repo fails with `branch` and nothing is written
