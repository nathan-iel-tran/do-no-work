## MODIFIED Requirements

### Requirement: Reusable review workflow
`.github/workflows/claude-review.yml` SHALL be a `workflow_call` workflow with `contents: read` and `pull-requests: write` only, at most one run per PR number (a newer run cancels the older). It SHALL skip PRs from forks (leaving the label to a human) without touching the label. For other PRs it SHALL remove `REVIEWED` when present on every run, then skip drafts. For the rest it SHALL check out the PR head, check out `scripts/claude-review-verdict.sh` from the `tools-ref` of the tools repository (default `main`, never the PR's own copy), run Claude with read-only tools (`Read`, `Grep`, `Glob`, `git diff`, `git log`) and a JSON schema requiring `verdict`, `summary` and `findings`, and pass the result to the verdict script. A step SHALL save the PR body to a file in the runner temp directory through an environment variable (never interpolated into the prompt); the review prompt SHALL name that file as untrusted data and SHALL instruct the reviewer to verify the `## Proof` section: it must be real output (a test run, command output or a screenshot) and not a claim, it must exercise the files and behaviour the diff touches, and a mismatched test count, output from unrelated tests, or a behaviour change with no proof is a blocking finding; where cheap it SHALL cross-check the named test files and test names against the diff and the repo. The prompt SHALL also instruct the reviewer to report newly added comments that justify or explain away questionable code as a finding to be fixed by changing the code, allowing only license headers, public API doc comments, vendor, platform or protocol constraints with a link, and lint suppressions with a reason. A failed proof check SHALL be reported as verdict `BLOCK`. `.github/workflows/review.yml` SHALL call it for this repo's own PRs from the same repository only.

#### Scenario: New push invalidates review
- **WHEN** a PR with the `REVIEWED` label gets a new commit
- **THEN** the workflow removes the label before the review starts

#### Scenario: Fork or draft PR
- **WHEN** the PR comes from a fork, or is a draft
- **THEN** no Claude review runs (and for a draft the label has already been removed)

#### Scenario: Verdict script source
- **WHEN** a PR modifies `scripts/claude-review-verdict.sh`
- **THEN** the workflow still runs the copy from the trusted `tools-ref`

#### Scenario: Proof is a claim
- **WHEN** the `## Proof` section says only "tested locally" or holds no output
- **THEN** the reviewer's instructions make that a blocking finding, the verdict is `BLOCK` and the verdict script leaves `REVIEWED` off

#### Scenario: Proof does not cover the diff
- **WHEN** the proof output is from tests unrelated to the changed files, its test count does not match, or a behaviour change has no proof
- **THEN** the reviewer's instructions make that a blocking finding

#### Scenario: Excusing comment
- **WHEN** the diff adds a comment that narrates or justifies questionable code
- **THEN** the reviewer's instructions make it a finding whose fix is to change the code
