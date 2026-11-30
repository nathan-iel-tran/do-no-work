## MODIFIED Requirements

### Requirement: Reusable review workflow
`.github/workflows/claude-review.yml` SHALL be a `workflow_call` workflow with `contents: read` and `pull-requests: write` only, at most one run per PR number (a newer run cancels the older). It SHALL skip PRs from forks (leaving the label to a human) without touching the label. For other PRs it SHALL remove `REVIEWED` when present on every run, then skip drafts, then skip with a notice when the `CLAUDE_CODE_OAUTH_TOKEN` secret is empty (Dependabot PRs), leaving the label to a human. For the rest it SHALL check out the PR head, check out `scripts/claude-review-verdict.sh` from the `tools-ref` of the tools repository (default `main`, never the PR's own copy), save the PR body to `.claude-review-input/pr-body.md` inside the workspace (never under `RUNNER_TEMP`, which the reviewer's `Read` cannot reach) and name that path in the prompt, run Claude with read-only tools (`Read`, `Grep`, `Glob`, `git diff`, `git log`) and a JSON schema requiring `verdict`, `summary` and `findings`, and pass the result to the verdict script. `.github/workflows/review.yml` SHALL call it for this repo's own PRs from the same repository only.

#### Scenario: New push invalidates review
- **WHEN** a PR with the `REVIEWED` label gets a new commit
- **THEN** the workflow removes the label before the review starts

#### Scenario: Fork or draft PR
- **WHEN** the PR comes from a fork, or is a draft
- **THEN** no Claude review runs (and for a draft the label has already been removed)

#### Scenario: No token secret
- **WHEN** the PR is opened by Dependabot and `CLAUDE_CODE_OAUTH_TOKEN` is empty
- **THEN** `REVIEWED` is removed when present, no Claude review runs and the job succeeds

#### Scenario: PR body readable on any runner
- **WHEN** the review runs on a GitHub-hosted or self-hosted runner
- **THEN** the PR body file the prompt names lies inside the workspace and is the file the save step wrote

#### Scenario: Verdict script source
- **WHEN** a PR modifies `scripts/claude-review-verdict.sh`
- **THEN** the workflow still runs the copy from the trusted `tools-ref`
