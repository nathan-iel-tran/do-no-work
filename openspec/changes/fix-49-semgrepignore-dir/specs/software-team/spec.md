## ADDED Requirements

### Requirement: Audited repo cannot stop or mute its audit through scanner ignore files
After cloning, `team-security` SHALL neutralise every entry named `.gitleaksignore` or `.semgrepignore` outside `.git` by its type: a regular file or a symlink SHALL be removed (the link itself, never its target), a directory SHALL be renamed to `<name>.dir`, or `<name>.dir.N` for the first N that is free, so the name never grows with the number of clashes (a name the repo already uses is never a failure), so its contents stay in scope and any finding under the renamed path is reported under the original repo path, and any other type SHALL be removed. It SHALL append one `notes` entry per neutralised entry to the run record and log it, naming the repo, the path, the type found and the action, as one entry per neutralised entry whatever characters the path holds (control characters are shown as `?`). The repo SHALL still be audited by every installed scanner and the model pass. Only a failed rename or removal SHALL stop the repo, and it SHALL be recorded as an error.

#### Scenario: Directory named .semgrepignore
- **WHEN** a repo holds the non-empty directory `docs/.semgrepignore/keep`
- **THEN** the repo is audited, its findings are reported, `keep` is still scanned, and `notes` says the directory was renamed

#### Scenario: Renamed directory is scanned and reported under its real path
- **WHEN** a scanner or the model pass reports a finding in `docs/.semgrepignore.dir/keep` after the rename, including under nested renamed directories
- **THEN** the finding, its fingerprint and the issue text use `docs/.semgrepignore/keep`

#### Scenario: Name collision and hostile path
- **WHEN** `docs/.semgrepignore.dir` already exists, or a parent directory name holds a newline
- **THEN** the directory is renamed to a free name, the note names it, and exactly one note per entry is recorded

#### Scenario: Symlink or FIFO named .semgrepignore
- **WHEN** the repo root `.semgrepignore` is a symlink or a FIFO
- **THEN** it is removed without being read or followed, the audit completes and `notes` names the type

#### Scenario: Ignore file mutes nothing
- **WHEN** a repo plants a regular `.semgrepignore` or `.gitleaksignore`
- **THEN** it is removed, its findings are reported and `notes` says it was removed
