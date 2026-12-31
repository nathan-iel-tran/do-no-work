## MODIFIED Requirements

### Requirement: Settings and environment checks
`dnw-doctor` SHALL compare the user's `~/.claude/settings.json` with `claude/settings.example.json` and warn for each hook command missing under its event, each hook command whose `if` filter differs from the example's (the fix says to set the example's `if`, or to delete the `if` line when the example has none), and each `permissions.deny` entry missing, treating the home directory path and `~` as equal, and SHALL warn when `statusLine` is not set. It SHALL warn when the settings file is absent and `fail` when it is not valid JSON. It SHALL NOT modify the settings file. It SHALL `fail` when no global git `user.email` is set, `warn` when the shell rc files do not source `dotfiles.sh`, and `warn` for each of `gh`, `jq`, `git`, `node`, `uv`, `gitleaks` and `shellcheck` that is not on `PATH`.

#### Scenario: Gaps in the user's settings
- **WHEN** the user's settings lack the `Stop` hook, the `Bash(sudo:*)` deny rule and `statusLine`
- **THEN** three `warn settings` findings name them, each with a fix naming the settings key to add
- **AND** the settings file is byte-identical afterwards and the exit code is 0

#### Scenario: Absolute home path in a hook command
- **WHEN** the user's settings spell a hook command with the absolute home path where the example uses `~`
- **THEN** that hook is not reported missing

#### Scenario: Invalid settings JSON
- **WHEN** the settings file is not valid JSON
- **THEN** a `fail settings` finding is printed and the exit code is 1

#### Scenario: Stale hook filter
- **WHEN** the user's `gate-self-merge` entry has `"if": "Bash(gh pr:*)"` and the example has no `if`
- **THEN** a `warn settings` finding says `hook filter differs` and its fix says to delete the `if` line
- **AND** when the user's entry has no `if` and the example has one, the fix says to set the example's `if`
