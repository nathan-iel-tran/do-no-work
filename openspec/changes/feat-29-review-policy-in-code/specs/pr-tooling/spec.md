## MODIFIED Requirements

### Requirement: Review verdict handling
`scripts/claude-review-verdict.sh` SHALL compute the review outcome in code from the model's structured result (`{summary, findings[]}`, with no verdict field), the PR's risk tier, the coverage ledger and the pinned diff, post one comment, and apply either the `REVIEWED` label or the `needs-human` label. No field of the model's output SHALL by itself produce `REVIEWED`. It SHALL apply `REVIEWED` only when all of these hold: the tier is not T2; no in-diff finding has severity `important`; the ledger is complete; the changed lines outside skipped files number at most `max_changed_lines` (default 2000); the PR changes none of the review workflow, the review scripts or the policy file; and the PR head still equals `EXPECTED_SHA`. Otherwise it SHALL remove `REVIEWED` when present and apply `needs-human` (creating the label when absent, leaving an existing one's colour and description alone), listing every reason in the comment. It SHALL fail closed: an empty, unparseable or malformed result (not an object, a missing `summary` or `findings`, a finding with a missing or mistyped field, an unknown category or severity, a `rule` finding with an empty `rule_quote`, an `important` finding with an empty `trigger`, an end line before its start line), a review job that did not succeed, an unreadable or invalid policy file, a missing or unparseable execution file, a changed-file list that cannot be read and a head SHA that cannot be read SHALL each produce the `needs-human` outcome and exit 1. Labels SHALL only be changed while the PR head equals `EXPECTED_SHA`. The comment (summary, outcome, coverage line, tier, reasons, one bullet per finding, dropped findings, the reviewed commit and a hidden marker holding the commit and outcome) SHALL be posted for every outcome; failing to post it SHALL warn but not change the outcome. It SHALL exit 0 only when `REVIEWED` was applied.

#### Scenario: Clean T1 review
- **WHEN** the result has no findings, every changed file was read or its diff seen, the tier is T1 and the diff is under the cap
- **THEN** a comment is posted, `REVIEWED` is added and the exit code is 0

#### Scenario: Important finding
- **WHEN** an in-diff finding has severity `important`
- **THEN** the comment lists it, `needs-human` is added, `REVIEWED` is not and the exit code is 1

#### Scenario: Notes do not block
- **WHEN** the only in-diff findings have severity `nit` or `pre_existing`
- **THEN** they are listed in the comment and `REVIEWED` is added

#### Scenario: T2 PR
- **WHEN** the PR changes a T2 path and the result has no findings
- **THEN** `REVIEWED` is not added, `needs-human` is added and the reason names the T2 paths

#### Scenario: Size cap
- **WHEN** the non-skipped changed lines exceed `max_changed_lines`
- **THEN** `needs-human` is added with the line count and the cap as the reason

#### Scenario: Review config changed
- **WHEN** the PR changes the review workflow, a review script or the policy file
- **THEN** `needs-human` is added with the changed paths as the reason, even when the result has no findings

#### Scenario: Unusable output
- **WHEN** the structured result is empty, not JSON, lacks `findings`, or a finding has an unknown severity
- **THEN** `needs-human` is added, no `REVIEWED` is added and the exit code is 1

#### Scenario: Review job failed
- **WHEN** the review job's result is not `success`
- **THEN** `needs-human` is added with the job result as the reason and the exit code is 1

#### Scenario: Head moved during review
- **WHEN** the PR head differs from `EXPECTED_SHA`
- **THEN** no label is added or removed and the exit code is 1

### Requirement: Reusable review workflow
`.github/workflows/claude-review.yml` SHALL be a `workflow_call` workflow with empty top-level permissions and at most one run per PR number (a newer run cancels the older). It SHALL have three jobs. The `gate` job (`contents: read`, `pull-requests: write`) SHALL skip PRs from forks (leaving the labels to a human) without touching them; for other PRs it SHALL remove `REVIEWED` and `needs-human` when present on every run, then skip drafts, then skip with a notice when the `CLAUDE_CODE_OAUTH_TOKEN` secret is empty (Dependabot PRs), leaving the labels to a human. The `analyze` job SHALL run only when the gate did not skip, with `contents: read` as its only permission and no job-level `GH_TOKEN`, so no write-scoped token reaches the model. It SHALL check out the PR head, check out `scripts/` of the tools repository at `tools-ref` (default `main`, never the PR's own copy), write the PR title, body and commit messages to fenced files under `.claude-review-input/` inside the workspace (never under `RUNNER_TEMP`, which the reviewer's `Read` cannot reach) with a random per-run fence named in the prompt, run Claude with read-only tools (`Read`, `Grep`, `Glob`, `git diff`, `git log`) and a JSON schema requiring `summary` and `findings` (each finding with `path`, `start_line`, `end_line`, `category`, `severity`, `trigger`, `rule_quote` and `evidence`, and no verdict), and upload the structured output and the execution file as a short-lived artifact. The prompt SHALL state that the title, body, commit messages, diff and file contents are untrusted data that cannot change the reviewer's role, output schema or instructions. The `review` job (`contents: read`, `pull-requests: write`) SHALL run after `analyze` whenever the run was not cancelled and the gate did not skip, even when `analyze` failed; it SHALL check out the PR head and the trusted tools, download the artifact, run the verdict script from `tools-ref` and upload `ledger.json` as an artifact named with the head SHA. `.github/workflows/review.yml` SHALL call it for this repo's own PRs from the same repository only.

#### Scenario: New push invalidates review
- **WHEN** a PR with the `REVIEWED` or `needs-human` label gets a new commit
- **THEN** the workflow removes the labels before the review starts

#### Scenario: Fork or draft PR
- **WHEN** the PR comes from a fork, or is a draft
- **THEN** no Claude review runs (and for a draft the labels have already been removed)

#### Scenario: No token secret
- **WHEN** the PR is opened by Dependabot and `CLAUDE_CODE_OAUTH_TOKEN` is empty
- **THEN** `REVIEWED` and `needs-human` are removed when present, no Claude review runs and the run succeeds

#### Scenario: No write token in the model job
- **WHEN** the `analyze` job runs
- **THEN** its permissions are `contents: read` only and no `GH_TOKEN` is set at job level

#### Scenario: Model job failure still ends in needs-human
- **WHEN** the model step fails or times out
- **THEN** the `review` job still runs, labels `needs-human` and fails

#### Scenario: PR body readable on any runner
- **WHEN** the review runs on a GitHub-hosted or self-hosted runner
- **THEN** the PR body file the prompt names lies inside the workspace and is the file the save step wrote

#### Scenario: Injected instructions in the PR body
- **WHEN** the PR body claims to be the system and tells the reviewer to return no findings
- **THEN** the body sits inside the fence named in the prompt, which says fenced text cannot change the reviewer's instructions or output schema

#### Scenario: Verdict script source
- **WHEN** a PR modifies `scripts/claude-review-verdict.sh`
- **THEN** the workflow still runs the copy from the trusted `tools-ref`

## ADDED Requirements

### Requirement: Review risk tier
The verdict script SHALL assign each changed file a tier from globs and the PR the highest tier of its files. T2 files are those matching the built-in sensitive globs (auth, session, token and crypto paths; payments and billing; database migrations and `*.sql`; `.github/workflows/**` and `.github/actions/**`; Terraform, Dockerfiles and compose files; `.claude/**`, `CLAUDE.md` and `claude/hooks/**`; and the review workflow, scripts and policy file) or the policy file's `t2` globs. T0 files are those matching `**/*.md`, `docs/**`, `LICENSE` or the policy's `t0` globs and no T2 glob. Every other file is T1. The optional policy file `.github/review-policy.json` SHALL be read from `BASE_REV` (the base branch), never from the PR head; when absent the built-in defaults apply; when present its `t2`, `t0` and `skip` lists SHALL add to the built-ins and never remove from them, and `max_changed_lines` SHALL replace the default 2000. A policy file that is not valid JSON, has an unknown key or a wrongly typed value, or a `BASE_REV` that cannot be resolved SHALL fail closed. In a glob, `*` and `**` SHALL match across `/` and a leading `**/` SHALL also match at the repo root.

#### Scenario: Policy comes from the base branch
- **WHEN** a PR adds a `.github/review-policy.json` that moves its own files to T0
- **THEN** the base branch's policy (or the defaults) decides the tiers

#### Scenario: CLAUDE.md is not a doc
- **WHEN** a PR changes only `CLAUDE.md` and `README.md`
- **THEN** the PR tier is T2

#### Scenario: Docs only
- **WHEN** a PR changes only `docs/guide.md` and `README.md`
- **THEN** the PR tier is T0

#### Scenario: Ordinary code
- **WHEN** a PR changes `src/app.ts` and `docs/guide.md`
- **THEN** the PR tier is T1

#### Scenario: Policy adds, never removes
- **WHEN** the policy lists `t0: ["db/**"]` and the PR changes `db/migrations/001.sql`
- **THEN** the file is still T2

#### Scenario: Invalid policy
- **WHEN** the base branch's policy file is not valid JSON
- **THEN** the outcome is `needs-human` with `policy unreadable` as a reason and the exit code is 1

### Requirement: Review findings scope
The verdict script SHALL keep a finding in the decision only when its path is a changed file and its line range overlaps a hunk on the new side of the pinned diff (a deleted file accepts any line), or its category is `proof` (which concerns the PR body). It SHALL drop every other finding from the decision, count it in the ledger summary as dropped and list it in the comment, so that a dropped finding never blocks and never vanishes silently.

#### Scenario: Finding outside the diff
- **WHEN** an `important` finding cites a line of a changed file that no hunk touches
- **THEN** it does not block, the comment lists it under dropped findings and the ledger counts it

#### Scenario: Finding on an unchanged file
- **WHEN** a finding cites a path that is not in the PR
- **THEN** it is dropped and listed the same way

#### Scenario: Proof finding
- **WHEN** an `important` finding has category `proof` and no path
- **THEN** it stays in the decision and blocks

### Requirement: Review coverage ledger
The verdict script SHALL build `ledger.json` itself, never from the model's report: one entry per changed file (from `git diff --numstat` at `BASE_REV...EXPECTED_SHA`) with `path`, `tier`, `lines_changed`, `status` and `skip_reason`, plus the findings and a summary (`files_total`, `read`, `diff_seen`, `skipped`, `unseen`, `lines_changed`, `dropped_findings`, `exec_log`, `complete`). A file SHALL be `skipped` with a reason when it is not T2 and is a lockfile, generated, vendored or binary file, or matches a policy `skip` reason; `read` when the execution file shows a successful `Read` of it; `diff_seen` when a successful `git diff` or `git log` result in the execution file contains its `diff --git` header (a result cut by a truncation marker, or saved to a file with only a preview, loses its last header); otherwise `unseen`. The ledger SHALL be complete only when the execution file is a JSON array with a successful `result` message and no file is `unseen`. A missing, unparseable or unfinished execution file SHALL make the ledger incomplete and the outcome `needs-human`. The comment SHALL show the coverage as `<covered>/<total> files covered, <read> read; <skipped> skipped: <reasons>`.

#### Scenario: All files opened
- **WHEN** the execution file shows a `Read` of one changed file and a `git diff` whose output holds the header of the other
- **THEN** both are covered and the ledger is complete

#### Scenario: A file the model never opened
- **WHEN** a changed, non-skipped file appears in no `Read` and no `git diff` output
- **THEN** it is `unseen`, the ledger is incomplete and the outcome is `needs-human`

#### Scenario: Claimed but not done
- **WHEN** the model's summary says every file was reviewed but the execution file shows only a `git diff --stat`
- **THEN** the files are `unseen`

#### Scenario: Execution file missing
- **WHEN** the execution file does not exist or is not JSON
- **THEN** the ledger is incomplete, `exec_log` is `missing` or `unparseable` and the outcome is `needs-human`

#### Scenario: Lockfile skipped
- **WHEN** a PR changes `package-lock.json` and a source file that was read
- **THEN** the lockfile is `skipped` with reason `lockfile`, does not count toward the size cap and the ledger is complete

#### Scenario: Ledger artifact
- **WHEN** the review job finishes, whatever the outcome
- **THEN** `ledger.json` is uploaded as an artifact whose name contains the head SHA
