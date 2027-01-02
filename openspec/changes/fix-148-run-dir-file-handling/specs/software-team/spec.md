## ADDED Requirements

### Requirement: Run directory files are placed fresh and read as copies
The dispatcher SHALL place every file it writes into a run directory (`issue.md`, `answer.md`) by building the content in its scratch directory, removing whatever is at the destination without following it, and creating the destination exclusively, so the result is always a new regular file. It SHALL read every file it takes from a run directory, and the worktree pointer and worktree entry files, by refusing anything that is not a regular file with a single name, copying it once to scratch with a size limit, and using only the copy. A refused read SHALL be logged and SHALL be treated as a missing file; this SHALL replace the reading of a present `HANDOFF.md` or `result.json` as a file of any type or size. Before it places or reads in a run directory, the dispatcher SHALL check that the directory and its parents below the state directory are real directories.

#### Scenario: A link or directory at the destination
- **WHEN** `issue.md` or `answer.md` in a kept run directory is a link to a file, a link to a directory, a real directory, or a link at the old temporary name
- **THEN** the dispatcher replaces it with a regular file holding the new content and nothing outside the run directory changes

The dispatcher SHALL also read the clone's `.git/info/exclude` file through these helpers, and SHALL refuse to run git in an engineer's worktree until the worktree pointer has been checked against the clone's worktree entry. That check covers a resume, the keep-or-remove decision for an existing worktree, the call to `safe-worktree-remove` and the worktree cleanup. The writable git paths in the engineer's sandbox settings SHALL come from the clone and the checked worktree entry, never from a git answer given inside the worktree.

#### Scenario: A worktree pointer that is a link
- **WHEN** a run is resumed, kept, replaced or cleaned up and `.git` in its worktree is a link, or holds anything other than the expected `gitdir:` line
- **THEN** the dispatcher runs no git command in that worktree, does not call `safe-worktree-remove`, fails the run with a reason naming the pointer, and writes no settings file from it

#### Scenario: A clone exclude file that is a link or a pipe
- **WHEN** `info/exclude` of a clone, or its `info` directory, is a link, a pipe or a directory
- **THEN** the dispatcher does not follow or wait on it and replaces it with a regular file holding the line it needs

#### Scenario: A legitimate resume
- **WHEN** a run is resumed and its worktree pointer is the regular file the dispatcher created
- **THEN** the sandbox settings list the clone's git directory as writable and the run continues as before

#### Scenario: A result file that is a link or a pipe
- **WHEN** `result.json` or `HANDOFF.md` is a link or a pipe
- **THEN** the dispatcher does not read it, logs the refusal and finalises the run as it does when the file is missing
