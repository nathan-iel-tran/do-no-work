## ADDED Requirements

### Requirement: Land check
`claude/skills/land/land.sh check <owner/repo> <pr> [--verdict <file>]` SHALL read the PR's head sha, state, draft flag, labels, status check rollup, merge state, head and base branch, and every changed file with its renamed-from path, and SHALL NOT label, comment, post a status or merge. Its last output line SHALL be one of `READY <sha>` (exit 0), `REFUSED: <reasons>` (exit 1), `NEEDS-REVIEW <sha>` (exit 3) or `OWNER-MERGE <url>: owner merge (<reasons>)` (exit 4); a usage or `gh` error SHALL exit 2.

It SHALL refuse when the PR is not open, is a draft, has no checks on its head, has any check that is not completed, or has any check whose conclusion is not success, neutral or skipped. A cancelled check SHALL NOT count when a check with the same name and workflow succeeded. It SHALL refuse when the merge state is anything but `CLEAN`, `HAS_HOOKS` or `BEHIND`.

It SHALL answer owner merge when a changed or renamed-from path matches, ignoring case, the built-in owner-only list or the repo's `owner_only` globs, or the head branch matches the built-in branch list or `owner_only_branches`. Both repo lists SHALL be read from `.github/review-policy.json` on the default branch; a missing file means the built-in lists only, and any other read or parse failure SHALL refuse. Paths and globs SHALL be compared lowercased with one leading dot stripped from each segment, and every glob SHALL match at any directory depth, so `pkg/.claude/hooks/x` matches `claude/hooks/*`. When the number of files the files API listed differs from the PR's `changedFiles`, or reaches the API's 3000-file cap, it SHALL answer owner merge, since unlisted files cannot be ruled out.

#### Scenario: CI applied REVIEWED
- **WHEN** every check is green, the merge state is clean, no owner-only path is touched and the newest `REVIEWED` label or unlabel event is a label by `github-actions[bot]`
- **THEN** the output lists `gh pr merge <pr> -R <owner/repo> --match-head-commit <sha>` and `land.sh after`, and the last line is `READY <sha>`

#### Scenario: Red check
- **WHEN** one check on the head failed
- **THEN** the last line is `REFUSED:` and names the check, and the exit status is 1

#### Scenario: Owner-only path
- **WHEN** the PR changes `.github/workflows/ci.yml` or renames a file away from `claude/hooks/`
- **THEN** the last line is `OWNER-MERGE <url>: owner merge (...)` and the exit status is 4

### Requirement: Head-bound reviewer verdict
When CI did not apply `REVIEWED`, `land.sh check` SHALL require `--verdict <file>`. Without it the last line SHALL be `NEEDS-REVIEW <sha>`. It SHALL refuse unless the file's last `Reviewed head:` line equals the full head sha and its last `VERDICT` line is exactly `VERDICT: PASS`. On a valid verdict it SHALL list `review-pass <owner/repo> <pr> <sha> <file>` when the repo is `nathan-iel-tran/do-no-work` and the PR is labelled `needs-human`, then `gh pr edit <pr> -R <owner/repo> --add-label REVIEWED` when the label is missing, then the pinned merge, each on its own line.

#### Scenario: Verdict for an older head
- **WHEN** the verdict says `Reviewed head: <old sha>` and the head has moved
- **THEN** the last line is `REFUSED:` and says the verdict is for another head

#### Scenario: Valid verdict, label missing
- **WHEN** the verdict passes the head and `REVIEWED` is not on the PR
- **THEN** the label command and the merge command are printed on separate lines and nothing is written

### Requirement: Merge command and after
The printed merge command SHALL always carry `--match-head-commit <full sha>`, SHALL carry `--squash` only when the base branch has no merge queue, and SHALL never carry `--auto` or `--admin`. `land.sh after <owner/repo> <pr>` SHALL run `pr-wait-merged`, SHALL print `NOT-MERGED` and exit 1 when it reports closed or dequeued, SHALL print `WAIT-FAILED` and exit with its status on a timeout or error, SHALL otherwise print `MERGED <merge commit sha>`, and for `nathan-iel-tran/do-no-work` (not a fork of the same name) SHALL run `dnw-apply` and print its last output line, exiting with its status.

#### Scenario: Merge queue
- **WHEN** the base branch has a merge queue
- **THEN** the merge command has no `--squash`

#### Scenario: Dequeued
- **WHEN** `pr-wait-merged` exits 1
- **THEN** `after` prints `NOT-MERGED`, does not run `dnw-apply` and exits 1
