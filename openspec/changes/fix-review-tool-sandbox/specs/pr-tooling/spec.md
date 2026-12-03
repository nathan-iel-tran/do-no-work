## MODIFIED Requirements

### Requirement: Reusable review workflow
`.github/workflows/claude-review.yml` SHALL be a `workflow_call` workflow with `contents: read` and `pull-requests: write` only, at most one run per PR number (a newer run cancels the older). It SHALL skip PRs from forks (leaving the label to a human) without touching the label. For other PRs it SHALL remove `REVIEWED` when present on every run, then skip drafts. For the rest it SHALL check out the PR head, check out `scripts/claude-review-verdict.sh` from the `tools-ref` of the tools repository (default `main`, never the PR's own copy), run Claude with `--permission-mode dontAsk` so the allowed tools are an allowlist (anything else is refused, not prompted) and exactly one allow rule, the fixed wrapper `scripts/claude-review-show.sh` loaded from `tools-ref` as a Bash rule (no `git` rule: a `git diff` or `git log` with free arguments can write files with `--output` or read process files; no bare `Read`, `Grep` or `Glob` rule: such a rule approves any absolute path, while `dontAsk` already runs reads inside the working directory), with `permissions.blockReadsOutsideWorkingDirectories` set so the file tools refuse paths outside the workspace in every mode (a symlink that resolves outside is refused too), and `Read`, `Grep` and `Glob` each denied under `/proc` (the model process's own environment holds the OAuth token) and under `.git` (where the action stores its token). The wrapper SHALL take only `diff`, `stat` or `log` and the paths of files the pull request changes, no option and no revision, take its range from `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA` set by the workflow, and run git with a cleared environment, no global config, no pager, literal pathspecs and fsmonitor, hooks, attributes file and external diff disabled and a JSON schema requiring `verdict`, `summary` and `findings`, and pass the result to the verdict script. `.github/workflows/review.yml` SHALL call it for this repo's own PRs from the same repository only.

#### Scenario: New push invalidates review
- **WHEN** a PR with the `REVIEWED` label gets a new commit
- **THEN** the workflow removes the label before the review starts

#### Scenario: Fork or draft PR
- **WHEN** the PR comes from a fork, or is a draft
- **THEN** no Claude review runs (and for a draft the label has already been removed)

#### Scenario: Verdict script source
- **WHEN** a PR modifies `scripts/claude-review-verdict.sh`
- **THEN** the workflow still runs the copy from the trusted `tools-ref`

#### Scenario: Git arguments that write or read files
- **WHEN** the reviewer runs `git log --output=<file>`, `git diff --no-index /dev/null /proc/self/environ`, or the wrapper with `--output=<file>` or a path the pull request does not change
- **THEN** the permission layer refuses the git commands, the wrapper refuses the rest, and nothing is written or printed

#### Scenario: Reads outside the workspace
- **WHEN** the reviewer reads `/etc/hostname`, or a file through a symlink the PR committed that resolves outside the workspace
- **THEN** the read is refused

#### Scenario: Shell operators on the wrapper rule
- **WHEN** the reviewer runs the wrapper with a redirect, `$(...)`, backticks, `;`, `&&`, `|`, a newline, a leading environment assignment or a trailing `&`
- **THEN** the permission engine refuses the call

#### Scenario: Wrapper range
- **WHEN** the reviewer runs the wrapper with a revision, a range or an option
- **THEN** it exits 2 and prints nothing from git
