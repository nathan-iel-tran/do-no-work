## Why

fix-146. `chief_src_lessons` in `bin/team-dispatch` picks any lesson whose `repos:` list includes the repo, even when the lesson also covers other repos. Lessons are about to be given to the engineers too, so a lesson must be used for a repo only when it belongs to that repo alone.

## What Changes

- One function in `bin/team-dispatch`, `lessons_for_repo <repo> <lessons-dir> <max>`, selects the lessons for a repo. The chief answer pass uses it; a later change can reuse it for engineers.
- A lesson is eligible for repo R only when its `repos` is exactly R and every source it lists is a pull request of R. Missing, empty or unreadable `repos` or `sources` make it ineligible. Names are compared whole and ignoring case. Stale lessons stay skipped.
- Eligible lessons are ranked by number of sources, then `last_verified` (newest first), then file name. The count and size limits are unchanged.
- A read or parse error fails the source as before and never falls back to unfiltered lessons.

## Impact

- `bin/team-dispatch`, `tests/team_chief_answer_lib.sh`, `tests/team_chief_answer_test.sh`, `tests/team_lessons_scope_test.sh`, `docs/team.md`, `docs/scripts.md`, `changelog.d/fix-146.md`.
- No change to `bin/team-lib.sh`, guard files or lesson files.
