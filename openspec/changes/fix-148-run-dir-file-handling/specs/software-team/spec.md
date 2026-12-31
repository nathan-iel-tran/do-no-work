## ADDED Requirements

### Requirement: Run directory files are placed fresh and read as copies
The dispatcher SHALL place every file it writes into a run directory (`issue.md`, `answer.md`) by building the content in its scratch directory, removing whatever is at the destination without following it, and creating the destination exclusively, so the result is always a new regular file. It SHALL read every file it takes from a run directory, and the worktree pointer and worktree entry files, by refusing anything that is not a regular file with a single name, copying it once to scratch with a size limit, and using only the copy. A refused read SHALL be logged and SHALL be treated as a missing file; this SHALL replace the reading of a present `HANDOFF.md` or `result.json` as a file of any type or size. Before it places or reads in a run directory, the dispatcher SHALL check that the directory and its parents below the state directory are real directories.

#### Scenario: A link or directory at the destination
- **WHEN** `issue.md` or `answer.md` in a kept run directory is a link to a file, a link to a directory, a real directory, or a link at the old temporary name
- **THEN** the dispatcher replaces it with a regular file holding the new content and nothing outside the run directory changes

#### Scenario: A result file that is a link or a pipe
- **WHEN** `result.json` or `HANDOFF.md` is a link or a pipe
- **THEN** the dispatcher does not read it, logs the refusal and finalises the run as it does when the file is missing
