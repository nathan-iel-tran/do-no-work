## Context
In a `changelog.d/` repo a pin branch can become unusable (it edits `CHANGELOG.md`, it adds more than one `chore-N` fragment, or its fragment number was taken), and the tool then moves the bump to the next name of the series `NO-TICKET-review-pin-<short>`, `-2`, `-3`, .... The first version found the branch by walking the series and stopping at the first name with no branch. After a supersede the owner closes the old PR and usually deletes its branch, so the walk stopped at the deleted first name, created it again and opened a second PR for the same bump while the good `-2` PR was listed as stale.

## Decision
Choose the pin branch from the open PRs, which are the state the owner sees and acts on, not from which branch names exist.

1. From the one open-PR list the tool already reads, take the PRs whose head matches `^NO-TICKET-review-pin-<short>(-[0-9]+)?$`, highest suffix first.
2. Read each one's changes against the default branch and judge it (superseded or usable). Print every superseded one. The first usable one, which is the highest suffix, is the pin PR. Its branch exists because its changes were read, so it is not looked up.
3. Only when no open PR is usable, walk the names from the unsuffixed one, skipping names that have an open PR (they were just judged superseded). The first name whose branch is absent is created. A branch that is present with no open PR is judged like any other: usable is reused and a PR is opened from it, superseded is printed and skipped.

Highest suffix first keeps the choice stable. If the reason a branch was superseded goes away (the other PR that took its number is closed), the older PR becomes usable again, but the newer one still wins, so the PR the owner was told to close stays the stale one.

## Supersede states
A name of the series, by branch, PR and fragment number. The tool lists open PRs only, so closed, merged and no PR are one state.

| Branch | PR | Number | Result |
|---|---|---|---|
| present | open | free | usable; the highest such suffix is refreshed in place, lower ones are `stale-pr` |
| present | open | taken, or edits `CHANGELOG.md`, or two chore fragments | `superseded=<url>`, `stale-pr`, no write |
| absent | open | any | cannot be read: the repo fails with no write (GitHub closes a PR when its branch is deleted, so this is a race or an API fault) |
| present | closed, merged or none | free | reached only when no open PR is usable: reused, PR opened from it |
| present | closed, merged or none | taken, or edits `CHANGELOG.md`, or two chore fragments | reached only when no open PR is usable: `superseded=<branch>`, skipped |
| absent | closed, merged or none | n/a | reached only when no open PR is usable: the name is free and is created |

A merged pin PR never gets this far while the merge stands: the default branch then carries the target SHA and the repo is `ok(current)`. If the merge is reverted and the branch was kept, a squash-merged branch still differs from the default branch by its caller and fragment, so it is reused and a PR opened from it. A branch merged with a merge commit has no changes left against the default branch and is reused too, but git then sees its bump as already merged, so the new PR would not carry the caller change. The CHANGELOG path on main reuses a kept branch the same way; this change leaves that case as it is (the owner deletes the branch).

## Trade-offs
- One compare call per open PR of the series instead of one per name walked. There are rarely more than two.
- A branch with no open PR at a higher suffix than the first absent name is left alone. It has no PR, so nothing duplicates.
- The walk in step 3 is kept so that a run that failed between writing the branch and opening the PR picks its branch up again, as the CHANGELOG path does.
