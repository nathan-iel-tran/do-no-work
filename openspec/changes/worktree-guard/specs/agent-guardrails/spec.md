## ADDED Requirements

### Requirement: Worktree guard
`worktree-guard` (PreToolUse on `Edit|Write|MultiEdit|Bash|Agent`) SHALL treat a git checkout as primary when `--git-dir` equals `--git-common-dir`, and SHALL act only on a primary checkout whose top level is under `$HOME/Github` and is not listed in `push-main-allow.txt` beside the hook. It SHALL never act on a linked worktree, and SHALL exit with no output before any git call when the target path is not under `$HOME/Github`. It SHALL fail open when `jq` is missing or the input cannot be parsed.

For Edit, Write and MultiEdit it SHALL answer `ask` when the target file exists and is tracked in such a checkout, the reason naming `git worktree add` with the repo path. An untracked or missing file, or a file outside a repo, SHALL get no decision.

For Bash it SHALL answer `ask` when a command segment runs `git stash` (bare, or with `push|save|pop|apply|drop|clear|branch|create|store` or a flag), `checkout`, `switch`, `reset`, `restore` or `commit`, optionally after `-C <dir>`, `-c <k=v>` or env assignments, in a such a checkout whose tracked files have uncommitted changes. The repo SHALL be the `-C` directory, else the session cwd. Heredoc bodies and quoted text SHALL NOT match. `git stash list|show`, status, log, diff, fetch, show and `worktree` subcommands SHALL get no decision, as SHALL a clean checkout.

For Agent with `tool_input.isolation` equal to `worktree` it SHALL inspect the primary checkout of the session cwd and answer `deny` when its current branch is not the default branch (`origin/HEAD`, else `origin/main`, else `origin/master`), the reason giving `git -C <repo> fetch && git -C <repo> switch <default>`; otherwise it SHALL run `git fetch -q origin` with an 8 second timeout and answer `deny` when `HEAD..origin/<default>` has commits, the reason giving `git -C <repo> pull --ff-only`. A failed fetch, a missing default branch or an Agent without worktree isolation SHALL get no decision.

#### Scenario: Tracked edit in a primary checkout
- **WHEN** Edit targets a tracked file in a primary checkout under `$HOME/Github`
- **THEN** the hook answers `ask` and the reason contains `git worktree add`

#### Scenario: Exempt targets
- **WHEN** the file is untracked, or the checkout is a linked worktree, or the repo is listed in `push-main-allow.txt`, or the path is outside `$HOME/Github`
- **THEN** the hook makes no decision

#### Scenario: Git mutation in a dirty primary checkout
- **WHEN** Bash runs `git stash` and the primary checkout has a modified tracked file
- **THEN** the hook answers `ask`; with a clean tree, or for `git status` or `git stash list`, it makes no decision

#### Scenario: Stale or off-branch agent base
- **WHEN** an Agent with isolation `worktree` is spawned and the primary checkout is on a feature branch, or is behind `origin/<default>` after the fetch
- **THEN** the hook answers `deny` with the fix command; when the fetch fails it allows

### Requirement: Worktree guard wiring
`claude/settings.example.json` SHALL wire `worktree-guard` under `PreToolUse` with matcher `Edit|Write|MultiEdit|Bash|Agent` and no `onFailure`.

#### Scenario: Wired
- **WHEN** the settings example is parsed
- **THEN** one `PreToolUse` entry has that matcher and runs `worktree-guard.sh`
