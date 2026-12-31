## ADDED Requirements

### Requirement: Action guard install
`install.sh` SHALL place `guard/gh` at `~/.local/share/do-no-work/guard/bin/gh` and `guard/pre-push` at `~/.local/share/do-no-work/guard/pre-push`, executable, as links or copies by the placement mode, and SHALL append, once, to each shell rc file it wires a line that puts that `bin` directory first on `PATH`. `install.ps1` gets the same through `install.sh --copy`. It SHALL skip all three, with a log line, while `~/.config/do-no-work/no-action-guard` exists.

#### Scenario: Default install
- **WHEN** the user runs `install.sh --no-deps` twice into an empty home
- **THEN** `~/.local/share/do-no-work/guard/bin/gh` and `~/.local/share/do-no-work/guard/pre-push` are executable
- **AND** the rc file holds the `PATH` line exactly once and no backup directory was created by the second run

### Requirement: Action guard repository enrolment
`install.sh --guard-repos DIR` SHALL enrol `DIR` when it is a git repository, otherwise each git repository directly under it, and exit without installing anything else; a `DIR` holding none SHALL exit 2. Enrolling SHALL write a shim as `pre-push` in the repository's hooks directory that runs the installed `guard/pre-push` with `--chained <hooks>/pre-push.dnw-chained`, or the chained hook alone when the guard is not installed.

#### Scenario: Enrol a repository without hooks
- **WHEN** the user runs `install.sh --guard-repos <repo>` on a repository with no `pre-push`
- **THEN** `pre-push` is the shim and a push to `main` from an agent session is refused

#### Scenario: No repository
- **WHEN** `DIR` holds no git repository
- **THEN** the exit code is 2

### Requirement: Action guard keeps existing hooks
Enrolling SHALL first move an existing `pre-push` that is not the shim to `pre-push.dnw-chained`. A repository where that name is taken, or whose hooks path is inside its work tree, SHALL be skipped with a message, and the run SHALL exit 1 after the other repositories. A repository whose `pre-push` or `pre-push.legacy` is already the shim SHALL only have the shim rewritten.

#### Scenario: Enrol with an existing hook
- **WHEN** a repository has its own `pre-push` and the user runs `install.sh --guard-repos <repo>` twice
- **THEN** `pre-push` is the shim, `pre-push.dnw-chained` is the old hook, and the second run changes nothing

#### Scenario: Tracked hooks directory
- **WHEN** a repository sets `core.hooksPath` to a directory in its work tree
- **THEN** nothing is written there, the message names the repository, and the exit code is 1

### Requirement: Action guard removal
`install.sh --unguard-repos DIR` SHALL, for the same set of repositories, remove the shim and move `pre-push.dnw-chained` back to the name the shim had, and exit. `install.sh --remove-action-guard` SHALL remove the two installed files, delete the `PATH` line from the rc files, create `~/.config/do-no-work/no-action-guard`, and exit. Shims left in repositories then run only their chained hook.

#### Scenario: Un-enrol
- **WHEN** the user runs `install.sh --unguard-repos <repo>` on an enrolled repository that had its own hook
- **THEN** `pre-push` is the old hook again and `pre-push.dnw-chained` is gone

#### Scenario: Remove and opt out
- **WHEN** the user runs `install.sh --remove-action-guard` and then `install.sh --no-deps`
- **THEN** neither installed file exists, no rc file holds the `PATH` line, and the second run logs that the action guard is skipped
