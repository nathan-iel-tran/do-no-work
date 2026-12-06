## MODIFIED Requirements

### Requirement: Reusable review workflow
`.github/workflows/claude-review.yml` SHALL be a `workflow_call` workflow with `contents: read` and `pull-requests: write` only, at most one run per PR number (a newer run cancels the older). It SHALL skip PRs from forks (leaving the label to a human) without touching the label. For other PRs it SHALL remove `REVIEWED` when present on every run, then skip drafts. For the rest it SHALL check out the PR head and the tools repository at `tools-ref` into `.claude-review-tools`, both without persisted credentials. `tools-ref` SHALL default to `main` and SHALL never be the PR's own head or copy, so `scripts/claude-review-verdict.sh` and `scripts/claude-review-show.sh` come from a trusted ref; `.github/workflows/review.yml` SHALL NOT set it. Right after both checkouts it SHALL remove, outside the tools checkout, every `.claude` directory, `.mcp.json` and `CLAUDE.local.md` of the PR checkout, and it SHALL run Claude with `--setting-sources user` (so a PR cannot add hooks, allow rules, MCP servers or local memory) and `--permission-mode dontAsk` (the allowed tools are an allowlist: anything else is refused, not prompted).

The model SHALL get exactly one allow rule, a Bash rule for the fixed wrapper `.claude-review-tools/scripts/claude-review-show.sh`: no `git` rule (a `git diff` or `git log` with free arguments can write files with `--output` or read process files) and no bare `Read`, `Grep` or `Glob` rule (such a rule approves any absolute path, while `dontAsk` already runs reads inside the working directory). The workflow SHALL set the wrapper's range through `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA` in the Claude step's environment, never through the model. It SHALL set `permissions.blockReadsOutsideWorkingDirectories` so the file tools refuse paths outside the workspace in every mode (a symlink that resolves outside is refused too), and deny `Read`, `Grep` and `Glob` each under `/proc` (the model process's own environment holds the OAuth token) and under `.git` (where the action stores its token).

The action's `settings` input (which PR content cannot change) SHALL hold exactly one `SessionStart` hook that rewrites the checkout's `origin` URL without the write-scoped credential the action writes there (`persist-credentials: false` on the checkout does not prevent it; the action restores the credential after the model ends), and nothing else that runs a command, writes a file or prints. Claude SHALL be run with a JSON schema requiring `verdict`, `summary` and `findings`, and the result passed to the verdict script.

Every step after the gate SHALL run only when the gate allowed the review, and neither workflow SHALL contain a probe, debug or experiment step, a temporary file, or a step that prints git configuration or the environment. `.github/workflows/review.yml` SHALL call the reusable workflow for this repo's own PRs from the same repository only.

#### Scenario: New push invalidates review
- **WHEN** a PR with the `REVIEWED` label gets a new commit
- **THEN** the workflow removes the label before the review starts

#### Scenario: Fork or draft PR
- **WHEN** the PR comes from a fork, or is a draft
- **THEN** no Claude review runs (and for a draft the label has already been removed)

#### Scenario: Tools source
- **WHEN** a PR modifies `scripts/claude-review-verdict.sh` or `scripts/claude-review-show.sh`
- **THEN** the workflow still runs the copies from the trusted `tools-ref`, which is `main` unless a caller pins a commit

#### Scenario: Tools ref other than main
- **WHEN** any workflow of this repo sets `tools-ref` to a value other than `main`, or to the PR head
- **THEN** the sandbox test fails

#### Scenario: Probe or ungated step
- **WHEN** either workflow gains a probe, debug or experiment step, a `/tmp` file, a git configuration or environment dump, or a step that is not gated on the review running
- **THEN** the sandbox test fails

#### Scenario: Git arguments that write or read files
- **WHEN** the reviewer runs `git log --output=<file>`, `git diff --no-index /dev/null /proc/self/environ`, or the wrapper with `--output=<file>` or a path the pull request does not change
- **THEN** the permission layer refuses the git commands, the wrapper refuses the rest, and nothing is written or printed

#### Scenario: Reads outside the workspace
- **WHEN** the reviewer reads `/etc/hostname`, or a file through a symlink the PR committed that resolves outside the workspace
- **THEN** the read is refused

#### Scenario: Shell operators on the wrapper rule
- **WHEN** the reviewer runs the wrapper with a redirect, `$(...)`, backticks, `;`, `&&`, `|`, a newline, a leading environment assignment or a trailing `&`
- **THEN** the permission engine refuses the call

#### Scenario: Token on disk during the model session
- **WHEN** the model session starts
- **THEN** the checkout's `origin` URL holds no credential, so `.git/config` has no token to read

#### Scenario: PR-committed project settings
- **WHEN** a PR commits `.claude/settings.json` with a hook and an extra allow rule, `.mcp.json` or `CLAUDE.local.md`
- **THEN** they are removed before the model starts and Claude loads user settings only, so no hook runs, no allow rule applies and no local memory loads

#### Scenario: In-workspace symlink to the git directory
- **WHEN** a PR commits a symlink inside the workspace to `.git/config` or `.git/HEAD`, to the `.git` directory, or to `.`
- **THEN** reading `.git/config` or `.git/HEAD` through it is refused
