# session-hooks Specification

## Purpose
Define what the session-start and PR context hooks inject into a Claude Code session and the limits each applies, so the docs and diagrams have a spec to match.
## Requirements
### Requirement: Session context injection
The `session-context` SessionStart hook SHALL print one `SessionStart` JSON object whose `additionalContext` carries the working context for a new session, and SHALL always exit 0.

#### Scenario: Knowledge base present
- **WHEN** `~/Github/personal-kb` exists and its daily log, todo and notes files yield content
- **THEN** the context contains the newest dated daily-log section, the "in progress" todo section and the "current work" notes section, each line clipped to 180 characters
- **AND** the context tells the agent not to re-read those files in full

#### Scenario: Knowledge base missing
- **WHEN** `~/Github/personal-kb` does not exist
- **THEN** the context says the knowledge base is not cloned and to skip those steps
- **AND** any HANDOFF section is still appended

#### Scenario: Slicing finds nothing
- **WHEN** the daily log or todo slice is empty
- **THEN** the context instead tells the agent to read the three files itself

#### Scenario: Handoff note
- **WHEN** the session's repo has `.claude/HANDOFF.md`
- **THEN** its first 25 lines (each clipped to 160 characters), `git status -sb` and the last five commits are appended
- **AND** the section is marked STALE when the handoff's `commit:` line differs from the current HEAD

### Requirement: Post-compaction reinjection
The `compact-reinject` hook SHALL print, as plain stdout, the digest file and the first 30 lines of the repo's `.claude/HANDOFF.md`, and SHALL always exit 0.

#### Scenario: Digest and handoff present
- **WHEN** `~/.claude/compact-digest.md` (or the path in `COMPACT_DIGEST`) is readable and the working directory has `.claude/HANDOFF.md`
- **THEN** both are printed, the handoff under a line saying git log and status win on disagreement

#### Scenario: Files missing
- **WHEN** neither file is readable
- **THEN** nothing is printed and the hook exits 0

### Requirement: Fast-forward on session start
The `auto-ff-pull` hook SHALL fast-forward the session's checkout only when it is clean, has no local commits and is behind its upstream, and SHALL report anything it leaves alone.

#### Scenario: Clean and behind
- **WHEN** the checkout has an upstream, no uncommitted changes, no commits ahead, and is behind
- **THEN** it runs `git pull --ff-only` and reports the number of commits pulled and the new HEAD

#### Scenario: Dirty or diverged
- **WHEN** the checkout is behind but has uncommitted changes, or is also ahead
- **THEN** it changes nothing and tells the agent to tell the user

#### Scenario: Nothing to do
- **WHEN** the directory is not a git repo, has no upstream, or is not behind
- **THEN** the hook prints nothing

#### Scenario: Fetch failure
- **WHEN** `git fetch` fails or exceeds 8 seconds
- **THEN** it reports that the state against upstream is unknown and pulls nothing

### Requirement: Pre-commit hook installation
The `precommit-install` hook SHALL install missing git hooks for a repo with `.pre-commit-config.yaml`, only when the repo's `origin` belongs to an owner listed in `CLAUDE_STOP_GATE_OWNERS`.

#### Scenario: Missing hooks in a trusted repo
- **WHEN** a hook type from `default_install_hook_types` (default `pre-commit`) has no file in the repo's common git hooks directory and `origin` is under a trusted owner
- **THEN** it runs `pre-commit install --install-hooks` with one `--hook-type` per type, bounded by `CLAUDE_PRECOMMIT_INSTALL_TIMEOUT` (default 60 seconds), and reports the result
- **AND** a failure is reported with the last ten lines of output

#### Scenario: Untrusted or already installed
- **WHEN** all hook types are installed, there is no config file, or the owner is not trusted
- **THEN** the hook prints nothing and installs nothing

#### Scenario: pre-commit not on PATH
- **WHEN** hooks are missing in a trusted repo and `pre-commit` is not installed
- **THEN** it reports the manual install command instead of running anything

### Requirement: Review path hint after PR creation
The `post-pr-create` PostToolUse hook SHALL tell the session how a new PR gets reviewed, and SHALL never add the `REVIEWED` label.

#### Scenario: CI review present
- **WHEN** a `gh pr create` result contains a PR URL and the repo's workflows reference `claude-review`, found in the local checkout when its origin matches the PR repo, else through the GitHub API at the PR head
- **THEN** the context says CI `claude-review` applies `REVIEWED`, to wait with `gh pr checks <n> --watch`, to merge only on `REVIEWED` plus green checks, and never to add the label

#### Scenario: No CI review
- **WHEN** the workflows are readable and none reference `claude-review`
- **THEN** the context tells the agent to spawn one reviewer agent and leave `REVIEWED` and the merge to the user

#### Scenario: Review path unknown
- **WHEN** the workflows cannot be read
- **THEN** the context says the path is unknown and gives both options

#### Scenario: Not a PR creation
- **WHEN** the command is not `gh pr create` or no PR URL is in the output
- **THEN** the hook prints nothing

