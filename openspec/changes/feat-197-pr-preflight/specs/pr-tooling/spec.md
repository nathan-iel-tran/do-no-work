## ADDED Requirements

### Requirement: Builder pre-push preflight
`pr-preflight [-C DIR] [--base REF]` SHALL check the branch in `DIR` (default `.`) against `REF` (default `origin/main`) with `git diff REF...HEAD` and print one `ok`, `FAIL` or `skip` line per finding, then a summary line `pr-preflight: N FAIL` (plus `, K skipped` when any check was skipped). In a repo with `openspec/config.yaml` it SHALL fail the `openspec` check when `bin/pr-size`'s code-line count is over 50, or the diff changes a file under `claude/hooks/`, `claude/agents/`, `claude/skills/`, `claude/rules.d/`, `.github/workflows/` or `claude/settings.example.json` (the paths the small-change lane excludes, plus the agent cards and skills it does not specify) and the diff has no OpenSpec change, printing `no OpenSpec change for N code lines` and, for the paths, naming them; an OpenSpec change is a file the diff adds or changes in `openspec/changes/<id>/` outside `archive/`, or a file it adds under `openspec/changes/archive/<name>/` (an archive move), so a deleted change folder and an edit to an already archived change do not count; with no OpenSpec change it SHALL also fail when the count cannot be read, printing `pr-size`'s output; it SHALL run `openspec validate <id> --strict` for each change folder outside `archive/` in which the diff adds or changes a file, failing on each one that fails, and when `openspec` is not on PATH it SHALL print a `skip` line naming the unvalidated folders and never an `ok` line for them. Without `openspec/config.yaml` it SHALL skip both checks with a printed note. It SHALL fail the `changelog` check when `scripts/changelog.sh` is missing or its `check` fails, and when the diff adds no `changelog.d/<type-N>.md` fragment. It SHALL fail the `exec` check for each added file under `bin/` or `scripts/` that is not in the index, or that starts with `#!` and whose index mode is not 100755, and for each added `bin/` command (a file directly in `bin/`, not `*.sh`) whose name `README.md` does not contain as a whole word. It SHALL exit 0 when no check failed, 1 when one failed, and 2 for bad arguments, a directory that is not a git repository a base that does not resolve or a base with no merge base with HEAD.

#### Scenario: Behaviour change with no change folder
- **WHEN** the branch adds more than 50 code lines and nothing under `openspec/changes/`
- **THEN** the `openspec` check prints `FAIL` with `no OpenSpec change for N code lines` and the exit code is 1

#### Scenario: Small edit to an agent card
- **WHEN** the branch changes 5 lines of `claude/agents/reviewer.md` and nothing under `openspec/changes/`
- **THEN** the `openspec` check prints `FAIL` with `no OpenSpec change for 5 code lines` and the file name

#### Scenario: Docs-only change
- **WHEN** the branch adds 3 lines of `docs/` text and a changelog fragment, with no change folder
- **THEN** every check is `ok` and the exit code is 0

#### Scenario: Archived change
- **WHEN** the diff only moves a change folder into `openspec/changes/archive/`
- **THEN** the move counts as an OpenSpec change and nothing is validated

#### Scenario: Deleted change folder
- **WHEN** the branch adds more than 50 code lines and only deletes `openspec/changes/<id>/`, or only edits a file under `openspec/changes/archive/`
- **THEN** the `openspec` check prints `FAIL` with `no OpenSpec change for N code lines`

#### Scenario: openspec missing
- **WHEN** a change folder is touched and `openspec` is not installed
- **THEN** the validation prints a `skip` line, never `ok`, and the exit code is not changed by it

#### Scenario: New script not executable
- **WHEN** the diff adds `bin/foo` starting with `#!` at mode 100644, or a new `bin/` command that `README.md` does not name
- **THEN** the `exec` check prints `FAIL` naming the file and the exit code is 1
