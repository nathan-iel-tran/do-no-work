## Why
The dispatcher places files in a run directory and reads files from it, and a resumed run keeps that directory with whatever it holds. Placing a file with `mv` or `>` onto an existing path, and reading a path without checking its type, treat a link, a directory or a pipe there like a plain file.

## What Changes
- One helper places a file: the content is built in the dispatcher's scratch directory, whatever is at the destination is removed without following it, and the destination is created exclusively. `team_fenced_file` uses it.
- One helper reads a file: anything that is not a regular file with a single name is refused, the content is copied once to scratch with a size limit, and only the copy is used. A refusal is logged and ends as a missing file does.
- The run directory and its parents below the state directory must be real directories before the dispatcher places or reads in it.
- Every dispatcher read and write of a run-directory file, and of the worktree pointer and worktree entry files, goes through these helpers; a test fails when a direct access is added.

- The clone's `info/exclude` file is read and placed through the same helpers.
- The worktree pointer is checked against the clone's worktree entry before any git command runs in a worktree: on a resume, when deciding to keep or remove an existing worktree, before `safe-worktree-remove`, and in cleanup. A failed check fails the run and leaves the worktree alone. The sandbox's writable git paths come from the clone and the checked entry.

## Impact
- Spec: `software-team` gains one requirement.
- Files: `bin/team-lib.sh`, `bin/team-dispatch`, `tests/team_run_files_test.sh`, `tests/team_eng_sandbox_test.sh`, `tests/team_dispatch_keep_test.sh`, `tests/team_dispatch_handoff_test.sh`, `docs/scripts.md`, `changelog.d/fix-148.md`.
