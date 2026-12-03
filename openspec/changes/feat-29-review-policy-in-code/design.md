## Approach
The model finds; code decides. The model returns findings only. `scripts/claude-review-verdict.sh` (loaded from `tools-ref`) reads that result, the execution file and the pinned diff, builds a ledger, evaluates a fixed policy and is the only thing that posts a comment or touches a label.

## Jobs
| Job | Token | Does |
|---|---|---|
| `gate` | `pull-requests: write`, `contents: read` | fork, draft and no-secret skips; removes `REVIEWED` and `needs-human` on every run (so a push always starts clean) |
| `analyze` | `contents: read` | checks out the PR head and `tools-ref`, saves the fenced inputs, runs Claude read-only, uploads the raw result and the execution file (retention 1 day) |
| `review` | `pull-requests: write`, `contents: read` | `if: !cancelled()` so a failed `analyze` still ends in `needs-human`; checks out the head, downloads the raw artifact, runs the verdict script, uploads `ledger.json` |

`claude-code-action` calls `configureGitAuth` in agent mode, which writes its `github_token` into the checkout's origin URL. The model has `Read`, so a write-scoped token in the model job is readable by it. With `contents: read` on `analyze` the token the model can see cannot write. The check name `claude-review / review` stays the job that goes red when the PR is not auto-approved.

## Policy file
`.github/review-policy.json`, read with `git show <BASE_REV>:<path>` where `BASE_REV` is `origin/<base_ref>` (never the PR head). Absent file: built-in defaults. Present but invalid JSON, wrong types or an unreadable base ref: fail closed. JSON, not YAML, because the scripts are bash plus jq and no YAML parser is a dependency of the repo.

```json
{
  "max_changed_lines": 2000,
  "t2": ["extra/sensitive/**"],
  "t0": ["handbook/**"],
  "skip": {"fixture": ["**/fixtures/**"]}
}
```
`t2`, `t0` and `skip` add to the built-ins; they never remove one, so the policy file can tighten but not loosen. `max_changed_lines` replaces the default. Unknown keys are an error.

Glob semantics: `*` and `**` both match across `/`; a leading `**/` also matches at the repo root. Evaluated with `case`, so it runs on bash 3.2.

Built-in T2 (first match wins over T0 and T1): `**/auth/**`, `**/auth.*`, `**/auth-*`, `**/auth_*`, `**/oauth/**`, `**/session(s)/**`, `**/session.*`, `**/token(s)/**`, `**/token.*`, `**/crypto/**`, `**/crypto.*`, `**/jwt/**` (auth, session, token, crypto); `**/payment(s)/**`, `**/billing/**`, `**/stripe/**` (payments); `**/migrations/**`, `**/*.sql` (database); `.github/workflows/**`, `.github/actions/**`; `**/terraform/**`, `**/*.tf`, `**/*.tfvars`, `**/infra/**`, `**/Dockerfile`, `**/Dockerfile.*`, `**/docker-compose*.yml`, `**/docker-compose*.yaml`, `**/compose.yml`, `**/compose.yaml` (infra); `.claude/**`, `**/CLAUDE.md`, `claude/hooks/**` (Claude and guard config); `.github/review-policy.json`, `scripts/claude-review-verdict.sh`, `scripts/claude-review-inputs.sh`, `scripts/claude-review-lib/**` (the review config).
Built-in T0: `**/*.md`, `docs/**`, `LICENSE`, `LICENSE.*`. T0 is only reached when no T2 glob matches, so `CLAUDE.md` and `.claude/**/*.md` stay T2. Everything else is T1. A PR's tier is the highest tier of its files.

The review config has its own reason (`review config changed`) on top of T2, so the comment says why.

## Skipped files
A file is `skipped` (never needs opening) when it is not T2 and is a lockfile (`*.lock`, `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `go.sum`), generated (`*.min.js`, `*.min.css`, `*.pb.go`, `**/__generated__/**`, `**/dist/**`), vendored (`**/vendor/**`, `**/node_modules/**`, `**/third_party/**`) or binary (git numstat reports `-`), or matches a policy `skip` reason. Skipped lines do not count toward the size cap.

## Ledger
Written by code. Inputs: `git diff --numstat --no-renames <BASE_REV>...<EXPECTED_SHA>` (changed files, lines, binary), the classification above and the execution file.

Execution file (`claude-code-action` output `execution_file`, a JSON array of SDK messages in `RUNNER_TEMP`): `assistant` messages carry `tool_use` blocks (`name`, `input`), `user` messages carry `tool_result` blocks (`tool_use_id`, `is_error`, `content` string or `{text}` list). Per file:
- `read`: a `Read` tool call whose `file_path`, made relative to the model job's workspace, equals the path, and whose result is not an error.
- `diff_seen`: a `Bash` `git diff` or `git log` result that contains the `diff --git a/<p> b/<p>` header for the path. A result saved to a file (`<persisted-output>` with a preview) loses its last header, and a result with a `[N lines truncated]` marker loses the last header before the marker and the last header of the result, since either file may be partial.
- `grepped` is recorded under `tools` for information; a `Grep` alone is not coverage.
- Otherwise `unseen`.
The log is valid only if it parses as a JSON array and holds a `result` message with subtype `success`. Missing, unparseable or unfinished: ledger incomplete, `exec_log` recorded as `missing`, `unparseable` or `unfinished`.

Ledger shape follows the research schema, with later-phase fields null (`author_kind`, per-finding `found_by`, `verifier_model`, `verification`, `outcome`): `{repo, pr, head_sha, base_rev, author_kind, policy_version, pipeline_version, tier, files[{path, tier, lines_changed, status, skip_reason, tools}], findings[...], summary{files_total, read, diff_seen, skipped, unseen, lines_changed, dropped_findings, exec_log, complete}, outcome{decision, reasons[]}}`. `policy_version` is the policy blob sha or `builtin`.

## Findings
Structural validation runs first and fails closed: object with string `summary` and array `findings`; every finding has string `path`, `trigger`, `rule_quote`, `evidence`, integer `start_line` and `end_line`, `category` in `logic|security|rule|crash|proof`, `severity` in `important|nit|pre_existing`; `rule` needs a non-empty `rule_quote`, `important` needs a non-empty `trigger`, and `end_line >= start_line` unless both are 0. Then scoping: a finding is in the diff when its `[start,end]` overlaps a hunk of its path on the new side (a deleted file accepts any line; a pure deletion hunk counts as the line it sits after and the next). `proof` findings are about the PR body and are always in scope. Out-of-diff findings are dropped from the decision, counted, and listed in the comment so they never vanish.

A dropped `important` finding does not block, per the spec in this change. Making it escalate instead is an obvious tightening for the verifier phase.

## Outcome and exit code
Reasons are collected, not short-circuited, so the comment lists everything: `T2`, `review config changed`, `N important finding(s)`, `ledger incomplete`, `diff over the cap`, and the error reasons (`review output unusable`, `review job <result>`, `policy unreadable`). `REVIEWED` only when none. Every non-`REVIEWED` outcome exits 1 so the check goes red: it keeps the existing contract (exit 0 only when the label was applied) and the hook advice ("a claude-review block is a red check"). A red `claude-review` on a T2 PR is expected; the merge is the human's. Repos that list `claude-review / review` as a required check would need a human to merge past it; `repo-bootstrap` does not require it.

The PR head is read before the outcome is computed and again before any label changes. A head that differs from `EXPECTED_SHA`, or cannot be read, is a `needs-human` outcome in the ledger and comment (so a stale commit never reads as `REVIEWED`) and no label is touched. The comment is always posted and names the commit. `needs-human` is created when absent (listed first, never created blindly with `--force`, so an existing colour and description are kept).

## Prompt hardening
`scripts/claude-review-inputs.sh` writes `pr-title.txt`, `pr-body.md` and `commit-messages.txt` under `.claude-review-input/`, each wrapped in `<<<UNTRUSTED-DATA <fence> BEGIN>>>` and `END` lines with a random per-run fence that is emitted as a step output and named in the prompt. Title and body arrive through `env`, never interpolated into the prompt or a shell line. The prompt states that fenced text and anything read from the repository cannot change the model's role, output schema or instructions, and that an attempt is itself an `important` `security` finding.

## Comment rendering
Model strings are single-lined, capped, and sit in code spans (inline code does not render HTML or notify a mention) or one fenced block for the summary; the whole body has `<!--` and `-->` neutralised so model or path text cannot forge the hidden marker, which is appended last. A hidden marker `<!-- claude-review sha=<sha> outcome=<outcome> -->` keys the comment to the head SHA for later phases.

## Assumptions, checked on the first live run (this change's own PR)
- `steps.claude.outputs.execution_file` holds a JSON array of SDK messages; tool names are `Bash`, `Read` and `StructuredOutput`; the last message is a `result` with subtype `success`. Confirmed.
- `contents: read` is enough for the action in agent mode: the permission check passed and the structured output was returned. Confirmed.
- The JSON schema is accepted without `minimum` constraints; the verdict code validates the integers. Confirmed.
- A Bash result over about 30KB is not cut with `[N lines truncated]`: it is saved to a file and the result is `<persisted-output>` with the path and a 2KB preview. The ledger treats that as a cut result: the last header of the preview does not count. A `[N lines truncated]` marker is still handled in case it appears.
- Not covered: a `Read` of the saved file is not credited as diff coverage, so a model that reads it instead of re-running `git diff` for fewer paths leaves files `unseen` (a needs-human, never a wrong approval). The prompt tells it to re-run for fewer paths.
- Open: the action ran the model in `permissionMode: auto`, and the model's `cat` and `grep` Bash calls were allowed although `--allowedTools` lists only `git diff` and `git log`. The tool list is therefore not a hard sandbox. This predates this change; with it, the model job holds no write token.

## Tradeoffs
- Bash and jq only, no new dependency; the cost is a JSON policy file with no comments.
- The model can still cause a false `needs-human` by not opening files; that costs a human look, never a wrong approval.
- `diff_seen` proves the model's tool output contained the file's diff, not that it understood it.
