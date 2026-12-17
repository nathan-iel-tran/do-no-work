## MODIFIED Requirements

### Requirement: Placement mode
`install.sh` SHALL place every managed file as a symlink into the checkout by default and as a copy when `--copy` is given. The managed set is: `home/gitconfig`, `home/gitignore_global`, `home/ohmyposh-theme.json` and `home/bashrc.d/dotfiles.sh` under the home directory; each `bin/*` file in `~/.local/bin`; each `claude/hooks/*.sh` and `claude/hooks/*.py` in `~/.claude/hooks`; each `claude/rules.d/*.md` in `~/.claude/rules.d`; each `claude/commands/*.md` in `~/.claude/commands`; each `claude/agents/*.md` in `~/.claude/agents`; each `claude/skills/<name>/` directory in `~/.claude/skills/<name>`; and the `drive/` directory (the browser-driving engine's source, `package.json` and `package-lock.json`, never a `node_modules` directory) in `~/.local/share/do-no-work/drive`, linked whole in link mode and copied file by file in copy mode. Before placing, it SHALL make `bin/*` and `claude/hooks/*.sh` executable in the checkout.

#### Scenario: Link mode
- **WHEN** the user runs `install.sh --no-deps` into an empty home
- **THEN** `~/.gitconfig` is a symlink to the checkout's `home/gitconfig`
- **AND** `~/.claude/skills/<name>` is a symlink to the whole skill directory
- **AND** `~/.local/share/do-no-work/drive` is a symlink to the checkout's `drive/`
- **AND** `~/.local/bin/safe-worktree-remove` and `~/.local/bin/dnw-drive` are executable

#### Scenario: Copy mode
- **WHEN** the user runs `install.sh --no-deps --copy`
- **THEN** every managed file is a regular file, not a symlink
- **AND** `~/.local/share/do-no-work/drive/package-lock.json` is a regular file with the checkout's bytes

#### Scenario: Unknown flag
- **WHEN** the user passes a flag `install.sh` does not define
- **THEN** it prints `unknown flag: <flag>` to stderr and exits 2 without installing anything

### Requirement: Paths an overlay cannot replace
An overlay file at `claude/hooks/*`, `claude/settings.example.json`, `claude/CLAUDE.md.example`, `install.sh`, `scripts/*`, `.github/*`, `drive/*`, or any test path (`tests/*`, `*/tests/*`, `*_test.*`, `test_*.py`) SHALL be ignored at install time. `scripts/install-manifest.sh` SHALL print `install-manifest: ignoring overlay/<path> (not overlayable); using the repo file` to stderr and use the repo file, or nothing if the repo has none. The deny list SHALL live in one place, `scripts/overlay-lib.sh`.

#### Scenario: Hand-placed overlay hook
- **WHEN** the overlay holds `claude/hooks/autonomy-gate.sh`
- **THEN** the installed `~/.claude/hooks/autonomy-gate.sh` links to the repo's hook
- **AND** the warning above is printed

#### Scenario: Overlay-only hook
- **WHEN** the overlay holds `claude/hooks/new-hook.sh` and the repo has no such file
- **THEN** it is not installed

#### Scenario: Overlay engine file
- **WHEN** the overlay holds `drive/package-lock.json`
- **THEN** the installed engine keeps the repo's lockfile and the warning names `overlay/drive/package-lock.json`

### Requirement: Windows installer
`install.ps1` SHALL locate Git Bash in the Program Files, Program Files (x86) or per-user `Programs\Git` locations and throw when none exists, SHALL pass the repo path to Git Bash through environment variables converted with `cygpath` (throwing on a non-zero exit or empty result), SHALL run `install.sh --copy --no-deps` there and throw when it fails, and SHALL add an `oh-my-posh` init line to the PowerShell profile once. Unless `-NoDeps` is given it SHALL install packages with `winget` first and throw when `winget` is missing; a package that fails to install SHALL produce a warning, not a stop. Unless `-NoDeps` is given, after `install.sh` succeeds it SHALL run `dnw-drive setup` through Git Bash and SHALL turn a failure of that step into a warning, not a stop.

#### Scenario: Install into a throwaway home on Windows
- **WHEN** CI runs `install.ps1 -NoDeps` with `HOME` pointing at an empty directory
- **THEN** `~/.claude/hooks/autonomy-gate.sh`, `~/.local/bin/safe-worktree-remove`, `~/.local/bin/dnw-drive` and `~/.local/share/do-no-work/drive/package.json` exist as regular files, not links
- **AND** `dnw-drive setup` was not run

#### Scenario: Git Bash missing
- **WHEN** none of the three Git Bash locations holds `bash.exe`
- **THEN** the script throws `Git Bash not found` and installs nothing

#### Scenario: Drive setup fails on Windows
- **WHEN** `install.ps1` runs without `-NoDeps` and `dnw-drive setup` exits non-zero
- **THEN** a warning names `dnw-drive setup`, and the script still finishes and exits 0

## ADDED Requirements

### Requirement: Drive runtime on install
Unless `--no-deps` is given, `install.sh` SHALL run the installed `~/.local/bin/dnw-drive setup` after placing files when `node` 22.12 or later and `npm` are on `PATH`, and SHALL log a failure and continue, as it does for the other dependency steps; when `node` or `npm` is missing or too old it SHALL log why it skipped the step. With `--no-deps` it SHALL NOT run it and SHALL print `drive: run dnw-drive setup to drive a browser`. The installers SHALL never place or create a `node_modules` directory under the home directory's installed engine or in the checkout.

#### Scenario: Setup with dependencies
- **WHEN** `install.sh` runs without `--no-deps`, with the package steps stubbed and a fake `node` (reporting 24.1.0) and `npm` on `PATH`
- **THEN** `dnw-drive setup` ran once after the engine files were placed

#### Scenario: No dependencies
- **WHEN** `install.sh --no-deps` runs
- **THEN** `dnw-drive setup` is not run and the reminder line is printed

#### Scenario: Setup fails during install
- **WHEN** `dnw-drive setup` exits 1 during `install.sh`
- **THEN** a `dnw-drive setup failed (continuing)` line is logged and the install still exits 0
