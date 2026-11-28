## ADDED Requirements

### Requirement: Session git hook install
`precommit-install` (SessionStart) SHALL read `cwd` from the hook JSON, find the git top level and do nothing, silently and with exit 0, unless `.pre-commit-config.yaml` exists there and `origin` is a GitHub URL owned by a user or organisation listed in `CLAUDE_STOP_GATE_OWNERS`. It SHALL read the hook types from `default_install_hook_types` in that file (default `pre-commit`) and check each exists in `$(git rev-parse --git-common-dir)/hooks`. When none is missing it SHALL print nothing. When some are missing and `pre-commit` is on PATH it SHALL run `pre-commit install --install-hooks` in the top level with a timeout of `CLAUDE_PRECOMMIT_INSTALL_TIMEOUT` seconds (default 60) and print `additionalContext` naming the installed types, or the failure and exit code. When `pre-commit` is not on PATH it SHALL print `additionalContext` saying so and naming the missing types. It SHALL always exit 0.

#### Scenario: Missing hook installed
- **WHEN** a trusted repo has `.pre-commit-config.yaml` and no `pre-commit` hook file
- **THEN** `pre-commit install` runs, the hook file exists afterwards and the context says it was installed

#### Scenario: Nothing missing
- **WHEN** every listed hook type already exists, or the repo is not trusted, or has no config
- **THEN** nothing is printed and `pre-commit` is not run

### Requirement: Secret block hook
`block-secrets` (PreToolUse) SHALL deny a tool call whose `tool_input` string values contain a literal AWS, GitHub, Anthropic, OpenAI, Slack, Stripe or Google key, a private key block, an authorization header token or a JWT, unless every match looks like a placeholder. The denial SHALL name the kind of secret and never print the value. It SHALL fail closed: missing `jq`, unparseable input or an unexpected failure SHALL deny.

#### Scenario: Literal secret
- **WHEN** a Bash command contains a GitHub token
- **THEN** the decision is `deny` and the reason does not contain the token

#### Scenario: Placeholder
- **WHEN** the command contains `ghp_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx`
- **THEN** no decision is made

### Requirement: Session fast-forward
`auto-ff-pull` (SessionStart) SHALL fetch with an 8 s timeout in the session repo when it has an upstream and, when the branch is only behind, clean and fast-forwardable, run `git pull --ff-only` and report it in `additionalContext`. When the tree is dirty, the branch has diverged, the fetch fails or the pull fails it SHALL leave the checkout alone and report why. When the branch is not behind it SHALL print nothing.

#### Scenario: Clean and behind
- **WHEN** the checkout is clean and one commit behind its upstream
- **THEN** it is fast-forwarded and the context names the new HEAD

#### Scenario: Dirty and behind
- **WHEN** the checkout has uncommitted changes and is behind
- **THEN** it is left alone and the context says so

### Requirement: Session-scoped stop gate
`stop-gate --baseline` (PreToolUse) SHALL, on the first tool call in a session for a git top level (taken from `tool_input.file_path` when present, else `cwd`), store a fingerprint of that tree (HEAD, `git diff HEAD`, untracked names and checksums) under the session's state, and SHALL print nothing. Later calls for the same top level SHALL not recompute it. At Stop, when a baseline exists for the top level and the current fingerprint equals it, `stop-gate` SHALL allow the stop without running the check, since the session changed nothing there. When no baseline exists, or the tree differs from it, the check runs as before.

#### Scenario: User edits, session read-only
- **WHEN** the tree was already dirty at the session's first tool call and the session has not changed it
- **THEN** the stop is allowed without running the check

#### Scenario: Session edits
- **WHEN** the session edits a file after the baseline was taken
- **THEN** the check runs

### Requirement: Post PR create repo resolution
`post-pr-create` SHALL derive the repository from the PR URL in the tool response, not from the hook `cwd` alone. It SHALL use the local workflows when the git top level of `cwd` has an `origin` for that repository and a workflow mentions `claude-review`. Otherwise it SHALL list `.github/workflows` of that repository at the PR head through `gh api` and search the files for `claude-review`. It SHALL say the repo has no CI review only when a workflow listing was obtained and none mentions it; when it could not be obtained the context SHALL say the review path is unknown and to check with `gh pr checks <N>`.

#### Scenario: Hook cwd is not the PR repo
- **WHEN** the hook `cwd` is not a git repo and the PR repo has `review.yml` calling `claude-review.yml` and `claude-review.yml`
- **THEN** the context says CI `claude-review` reviews the PR

#### Scenario: Remote unreadable
- **WHEN** the hook `cwd` is not the PR repo and `gh api` fails
- **THEN** the context says the review path is unknown and does not say there is no CI review
