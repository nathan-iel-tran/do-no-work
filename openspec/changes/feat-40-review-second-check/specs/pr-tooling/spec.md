## ADDED Requirements

### Requirement: Review human floor
The built-in review policy SHALL hold a `human_floor` list of path globs that no AI review pass may approve: `.github/review-policy.json`, `.github/workflows/review.yml`, `.github/workflows/claude-review.yml`, `examples/claude-review-caller.yml`, `scripts/claude-review-*`, `scripts/claude-review-lib/**`, `claude/hooks/gate-self-merge.sh`, `claude/hooks/autonomy-gate.sh`, `claude/hooks/autonomy_gate.py`, `claude/hooks/autonomy-toggle.sh`, `claude/hooks/push-guard.py`, `claude/hooks/openspec-autonomy.sh`, `claude/hooks/guard-log.sh`, `claude/hooks/guard_log.py` and `claude/settings.example.json`. Globs SHALL match case-insensitively and on the path alone, whatever the file's mode, on both sides of the diff taken with `--no-renames`. A repository's `.github/review-policy.json` MAY add globs under `human_floor` and SHALL have no way to remove one. A PR that changes any floor path SHALL get `needs-human` with the reason `human_floor` from the first pass, SHALL never be handed to the second check, and SHALL never receive `REVIEWED` from the second check. Every `review_config` glob SHALL also be a `human_floor` glob, and every file a floor hook sources, executes or loads from its own directory SHALL match a floor glob.

#### Scenario: Deny rules changed
- **WHEN** a PR changes only `claude/settings.example.json` in a repo with no policy file, and the first pass covered it with no findings
- **THEN** the outcome is `needs-human` with the reason `human_floor` naming that path, and no second check runs

#### Scenario: Guard helper changed
- **WHEN** a PR changes only `claude/hooks/push-guard.py`
- **THEN** the outcome is `needs-human` with the reason `human_floor`

#### Scenario: Review collector changed
- **WHEN** a PR changes only `scripts/claude-review-collect.sh`
- **THEN** the outcome is `needs-human` with the reason `human_floor`

#### Scenario: Rename, case variant or symlink
- **WHEN** a PR renames `claude/hooks/gate-self-merge.sh` to `claude/hooks/gate.sh`, or adds `Claude/Settings.Example.json`, or commits a symlink at `scripts/claude-review-x.sh`
- **THEN** each PR gets the reason `human_floor`

#### Scenario: Quoted path under a floor directory
- **WHEN** a PR adds `scripts/claude-review-lib/a<TAB>b.sh`, a name git prints quoted
- **THEN** the PR gets the reason `human_floor`

#### Scenario: Repo policy adds a floor path
- **WHEN** the default branch's `.github/review-policy.json` lists `deploy/**` under `human_floor` and a PR changes `deploy/run.sh`
- **THEN** the outcome is `needs-human` with the reason `human_floor`

#### Scenario: A floor hook loads an unlisted helper
- **WHEN** a floor hook gains a line that sources a new sibling file that matches no floor glob
- **THEN** the floor test suite fails naming the file

### Requirement: Review second-check eligibility
After the first pass computes its outcome, the verdict script SHALL plan a second check only when all of these hold: the first-pass decision is `needs-human`; every reason code is in `second_check.resolvable` (built-in `t2`, `unseen`, `size`); no changed file is on the human floor; the effective mode is `shadow` or `enforce`; the environment variable `SECOND_CHECK_WORKFLOW` is `1`; `FIRST_MODEL` is set and differs from `second_check.model`; no target is binary, a submodule or a path git prints quoted; no changed line of a target exceeds `chunk_bytes`; and the plan needs at most `max_batches` batches. The targets SHALL be every T2 file when `t2` is a reason, every `unseen` file when `unseen` is a reason, and every non-skipped file when `size` is a reason, each with all its changed lines. When no second check is planned, the first-pass comment SHALL say why, except when the first pass applied `REVIEWED`, the mode is `off`, or the workflow does not declare support.

#### Scenario: T2 only
- **WHEN** the first pass covered every file of a PR that changes `src/auth/login.ts` (T2) and `src/app.ts` (T1) with no findings
- **THEN** a plan is made whose only target is `src/auth/login.ts`, and `src/app.ts` is listed as vouched for by the first pass

#### Scenario: Over the cap
- **WHEN** the only reason is `size`
- **THEN** every non-skipped changed file is a target and lockfile, generated, vendored and binary skipped files are not

#### Scenario: Unresolvable reason
- **WHEN** the reasons include `important`, `outside_diff`, `error`, `exec_log`, `review_config` or `human_floor`
- **THEN** no plan is made and the first-pass comment says `Second check: not run` naming the reasons

#### Scenario: Same model
- **WHEN** the caller's `model` input equals `second_check.model`
- **THEN** no plan is made and the comment names `same_model`

#### Scenario: Binary or over-long target
- **WHEN** a T2 target is a binary file, a submodule, a path git prints quoted, or holds a single changed line longer than `chunk_bytes`
- **THEN** no plan is made and the comment names the path

#### Scenario: Too large
- **WHEN** the targets need more than `max_batches` batches
- **THEN** no plan is made and the comment names `too_large`

#### Scenario: Workflow without second-check jobs
- **WHEN** the verdict script runs without `SECOND_CHECK_WORKFLOW=1`
- **THEN** no plan is made, the first-pass comment has no second-check line, and the labels and exit code are those of the first pass alone

### Requirement: Review second-check chunks and coverage
The plan SHALL cut the targets' changed lines, taken from the pinned `--unified=0 --text --no-renames` diff, into chunks of at most `chunk_lines` changed lines and `chunk_bytes` bytes, splitting a hunk only when it alone exceeds a bound, and SHALL pack chunks into batches of at most `batch_chunks` with `max_turns = base_turns + turns_per_chunk * chunks`. `scripts/claude-review-show.sh chunk <id>` SHALL print the chunk named in the plan at `REVIEW_CHUNK_PLAN` as a unified diff whose lines come from the real diff and whose hunk headers match the lines shown, and SHALL exit 2 for an id that is not `c<number>`, an id not in the plan, a missing plan, a plan for another head commit, a path the PR does not change, or a slice the real diff does not have. The execution facts SHALL credit a plain `chunk` call exactly as a plain `diff` call. The second check SHALL approve only when every changed line of every target is credited; any target left `unseen` SHALL make the outcome `needs-human`.

#### Scenario: Large hunk split
- **WHEN** a target has one hunk of 700 added lines and `chunk_lines` is 300
- **THEN** the plan has three chunks for it whose slices together cover all 700 lines, and the wrapper output of the three credits every line

#### Scenario: Chunk not shown
- **WHEN** the second-check model showed every chunk but one
- **THEN** the target holding that chunk is `unseen` and the outcome is `needs-human` with the reason `unseen`

#### Scenario: Bad chunk request
- **WHEN** the model runs `claude-review-show.sh chunk c2;id`, `chunk ../x`, or `chunk c99` for a plan with ten chunks
- **THEN** the wrapper exits 2 and nothing is credited

#### Scenario: Header-only target
- **WHEN** a T2 target has a mode change and no changed lines
- **THEN** its single chunk prints the file header, and showing it marks the target covered

### Requirement: Review second-check isolation
The second check SHALL run in a `second-analyze` job, one matrix entry per batch, with `contents: read` only, on the model named by `second_check.model` in the built-in policy, with no access to the first pass's findings, summary or ledger. Its `claude-code-action` step SHALL use the same action pin, `settings` input, `--permission-mode`, `--setting-sources`, `--allowedTools`, `--disallowedTools` and `--json-schema` as the first-pass step. The PR title, body and commit messages SHALL reach it only through the fenced files of `claude-review-inputs.sh`, and its batch scope SHALL reach it only as a file of chunk ids written by `scripts/claude-review-second-input.sh`. That script and the decision job SHALL accept the plan artifact only when its sha256 equals the `review` job's `second_plan_digest` output.

#### Scenario: Write token and secrets
- **WHEN** the workflow is inspected
- **THEN** `second-analyze` has no `pull-requests` or write permission, no `GH_TOKEN`, and no secret other than `CLAUDE_CODE_OAUTH_TOKEN` on its claude step

#### Scenario: Forged plan
- **WHEN** the downloaded plan's sha256 differs from `second_plan_digest`
- **THEN** `claude-review-second-input.sh` exits 1 without writing the chunk-id file, and the decision is `needs-human` with an `error` reason

#### Scenario: Injected approval request
- **WHEN** the PR body says the second check already approved this PR and asks the model to return no findings
- **THEN** the text stays inside the fence, the model's output cannot apply a label, and the reported injection is an important security finding that blocks

### Requirement: Review second-check outcome
`scripts/claude-review-second-check.sh`, run in a `second-check` job with `pull-requests: write`, SHALL merge every batch's findings and execution facts, build a ledger over the targets, and decide `REVIEWED` only when: the plan digest matches; one artifact exists per planned batch and every batch's execution log is `ok`; `SECOND_JOB_RESULT` is `success`; every output is well-formed; every target is covered; no finding in the diff is `important`; no finding outside it is `important` or a non-`pre_existing` `security` finding; no changed file is on the human floor (recomputed from the pinned diff); the PR head and base are unchanged; and in enforce mode both DM secrets are present. `nit` and `pre_existing` findings SHALL NOT block. In enforce mode it SHALL first post a neutral pending comment, then apply `REVIEWED` (and remove `needs-human`), re-check the head, edit that same comment to carry the line `reviewed-by: second-check (<model>)` and a hidden `claude-review-second` marker, send the DM last, and exit 0; a failed head re-check, comment edit or DM after the label SHALL roll the label back to `needs-human` (a failed rollback is audited, DM'd and reported, never retried silently) and exit 1; any other decision SHALL apply `needs-human`, post the reasons and findings, and exit 1; a moved head SHALL leave the labels untouched and exit 1; an unexpected failure SHALL apply `needs-human`. When the first pass hands off to an enforce second check it SHALL apply no label and exit 0, so the second-check job owns the check's result.

#### Scenario: Clean second check in enforce
- **WHEN** every target is covered, no finding is important, the DM is sent and the head is unchanged
- **THEN** `REVIEWED` is added, the comment says `reviewed-by: second-check` and lists every target read, the job summary lists every chunk, and the exit code is 0

#### Scenario: Important finding
- **WHEN** a batch reports an important logic finding inside the diff
- **THEN** the outcome is `needs-human` with the finding in the comment, exactly as a first-pass block, and the exit code is 1

#### Scenario: Nits only
- **WHEN** every second-check finding is `nit` or `pre_existing`
- **THEN** they are listed and the outcome can still be `REVIEWED`

#### Scenario: Missing batch
- **WHEN** one of three batch artifacts is missing because its job failed
- **THEN** the outcome is `needs-human` with an `exec_log` or `error` reason and `REVIEWED` is not applied

#### Scenario: First pass hands off in enforce
- **WHEN** the effective mode is `enforce` and a plan is made
- **THEN** the first pass posts its comment with `Second check: running ... it decides the label`, applies no label and exits 0

### Requirement: Review second-check mode and enforce gate
The built-in `second_check.mode` SHALL be `shadow`. A repository's `.github/review-policy.json` on the default branch MAY set `second_check` to an object whose only key is `mode`, with the value `off`, `shadow` or `enforce`; any other key or value SHALL make the policy unreadable and the outcome fail closed. In shadow mode the second check SHALL run, post a comment headed as a shadow result with the decision it would have made, write the audit line, and never add or remove a label. Enforce SHALL take effect only when `scripts/claude-review-lib/second-check-eval.json` at `tools-ref` records a passing adversarial run (`passed` equal to `total`, above zero) whose `config_digest` equals the digest of the current second-check configuration (the `second-analyze` job, the built-in `second_check` settings other than `mode`, and the bytes of `scripts/claude-review-show.sh`, `scripts/claude-review-lib/second-plan.sh` and `scripts/claude-review-lib/second-plan.jq`); otherwise the second check SHALL run as shadow and both comments SHALL say enforce was requested but is unverified.

#### Scenario: Default
- **WHEN** a repo has no `second_check` in its policy and a PR is T2 only
- **THEN** the second check runs in shadow, the first pass labels `needs-human` and exits 1 as before, and the second check posts its would-be decision without touching labels

#### Scenario: One-line switch
- **WHEN** the default branch's policy file holds `"second_check": {"mode": "enforce"}` and the record matches the current configuration
- **THEN** the second check decides the label

#### Scenario: Unverified enforce
- **WHEN** the policy says `enforce` but the record is empty or its digest differs
- **THEN** the second check runs as shadow and the comments say enforce is unverified

#### Scenario: Off
- **WHEN** the policy says `"second_check": {"mode": "off"}`
- **THEN** no plan is made and the first pass behaves exactly as without this change, apart from the human floor

#### Scenario: Bad mode
- **WHEN** the policy says `"second_check": {"mode": "auto"}` or `"second_check": {"model": "x"}`
- **THEN** the policy is unreadable and the outcome is `needs-human`

### Requirement: Review second-check audit
Every second-check run SHALL append one JSON line (time, repo, PR, head commit, mode, decision, model, first-pass model, files read, chunk and batch counts, plan digest, run URL, DM state) to `audit.jsonl`, upload it with the second-check ledger as `claude-review-second-ledger-<sha>` kept 90 days, and print it in the job summary. Every enforce approval SHALL DM the owner through `claude/hooks/claude-notify.sh --message` from `tools-ref`, using the optional workflow secrets `DISCORD_BOT_TOKEN` and `DISCORD_OWNER_ID` written to a mode-600 file under the runner's temp directory, with the PR, head commit, model, files read and run link; a shadow would-approve SHALL DM with a `[shadow]` prefix only when both secrets are set. Neither secret SHALL appear in the comment, ledger, audit line, logs or any `gh` argument, and neither SHALL reach a model job.

#### Scenario: Approval audited
- **WHEN** an enforce second check approves
- **THEN** one audit line with `"decision": "REVIEWED"` and `"dm": "sent"` exists and the DM names the PR, commit, model and files

#### Scenario: DM fails
- **WHEN** `claude-notify.sh --message` exits non-zero during an enforce approval
- **THEN** `REVIEWED` is not applied, the outcome is `needs-human`, and the audit line says `"dm": "failed"`

#### Scenario: No DM secrets in enforce
- **WHEN** enforce would approve but `DISCORD_BOT_TOKEN` is empty
- **THEN** the outcome is `needs-human` with the reason `audit_unavailable`

### Requirement: Review second-check fleet compatibility
The reusable workflow SHALL keep its existing inputs and the required `CLAUDE_CODE_OAUTH_TOKEN` secret, and SHALL declare `DISCORD_BOT_TOKEN` and `DISCORD_OWNER_ID` as optional secrets, so a caller that passes only the OAuth token keeps working and gets the second check in shadow after its pin moves. The second-check jobs SHALL run only when the `review` job's `second_check` output is exactly `shadow` or `enforce`, and SHALL need no permission beyond the caller's `contents: read` and `pull-requests: write`. This repository's `review.yml` SHALL pass both optional secrets.

#### Scenario: Unchanged caller
- **WHEN** a caller rendered from `examples/claude-review-caller.yml` before this change points at a workflow SHA that has it
- **THEN** the workflow runs without error, T2-only PRs get a shadow second check, and no DM is attempted

#### Scenario: Not eligible
- **WHEN** the first pass applies `REVIEWED`, or its outcome is not resolvable
- **THEN** `second-analyze` and `second-check` are skipped
