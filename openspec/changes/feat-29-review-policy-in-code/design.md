## Approach
The model finds; code decides. The model returns findings only. `scripts/claude-review-verdict.sh` (loaded from `tools-ref`) reads that result, the execution file and the pinned diff, builds a ledger, evaluates a fixed policy and is the only thing that posts a comment or touches a label.

## The model's one command
`Bash(git diff:*)` and `Bash(git log:*)` take any arguments, so `git log -1 --format=%B --output=$HOME/.gitconfig <sha>` writes author-controlled text to any file the runner user owns (a planted `core.fsmonitor` in a self-hosted `$HOME` would run in a later job's checkout with that job's token; on a hosted runner an overwritten action file could forge the artifact), and `git diff --no-index` takes any two paths. The `--output` deny rule matched only right after `git diff`. The model's Bash is therefore one fixed wrapper, `scripts/claude-review-show.sh` from `tools-ref`: `diff`, `stat` or `log` plus the paths of files the pull request changes, no option and no revision, range from `REVIEW_BASE_REV` and `REVIEW_HEAD_SHA` set by the workflow, git run with `env -i`, no global config, no pager, literal pathspecs and the local-config hooks disabled. Its output is the only thing that earns diff coverage.

## Jobs
| Job | Token | Does |
|---|---|---|
| `gate` | `pull-requests: write`, `contents: read` | fork, draft and no-secret skips; removes `REVIEWED` and `needs-human` on every run (so a push always starts clean) |
| `analyze` | `contents: read` | wipes the workspace, checks out the PR head and `tools-ref`, saves the fenced inputs, runs Claude read-only with credentials scrubbed from its subprocesses, uploads the raw result and the execution file (retention 1 day) |
| `review` | `pull-requests: write`, `contents: read` | `if: !cancelled()` so a failed `analyze` still ends in `needs-human`; wipes the workspace, checks out the head, downloads the raw artifact, runs the verdict script (the only step with `GH_TOKEN`), uploads `ledger.json` |

`claude-code-action` calls `configureGitAuth` in agent mode, which writes its `github_token` into the checkout's origin URL. The model has `Read`, so a write-scoped token in the model job is readable by it. With `contents: read` on `analyze` the token the model can see cannot write. The check name `claude-review / review` stays the job that goes red when the PR is not auto-approved.

## Policy file
`.github/review-policy.json`, read from `POLICY_REV`, which the workflow sets to `origin/<default branch>` (`github.event.repository.default_branch`). Never the PR head, and never `origin/<base_ref>`: the author picks the base of a same-repo PR, so a branch without the default branch's `t2` globs would otherwise loosen the tiers. Absent file: built-in defaults. Present but invalid JSON, wrong types or an unreadable revision: fail closed. JSON, not YAML, because the scripts are bash plus jq and no YAML parser is a dependency of the repo.

```json
{
  "max_changed_lines": 2000,
  "t2": ["extra/sensitive/**"],
  "t0": ["handbook/**"],
  "skip": {"fixture": ["**/fixtures/**"]}
}
```
`t2`, `t0` and `skip` add to the built-ins; they never remove one, so the policy file can tighten but not loosen. `max_changed_lines` replaces the default. Unknown keys are an error.

Glob semantics: `*` and `**` both match across `/`; a leading `**/` also matches at the repo root; a trailing `/**` also matches the directory itself (`.claude/**` matches a symlink named `.claude`). Evaluated with `case`, so it runs on bash 3.2. T2 globs are matched case-insensitively (`shopt -s nocasematch`), because macOS and Windows checkouts treat `.Claude/` and `claude.md` as the real files; T0 and `skip` stay case-sensitive so case can only move a file up a tier, never down. A file whose mode is a symlink or a submodule in either revision is T2, and so is a path git quotes in its output (a control character in the name defeats every glob, so it is not matched against any).

Built-in T2 (first match wins over T0 and T1): `**/auth/**`, `**/auth.*`, `**/auth-*`, `**/auth_*`, `**/oauth/**`, `**/session(s)/**`, `**/session.*`, `**/token(s)/**`, `**/token.*`, `**/crypto/**`, `**/crypto.*`, `**/jwt/**` (auth, session, token, crypto); `**/payment(s)/**`, `**/billing/**`, `**/stripe/**` (payments); `**/migrations/**`, `**/*.sql` (database); `.github/workflows/**`, `.github/actions/**`; `**/terraform/**`, `**/*.tf`, `**/*.tfvars`, `**/infra/**`, `**/Dockerfile`, `**/Dockerfile.*`, `**/docker-compose*.yml`, `**/docker-compose*.yaml`, `**/compose.yml`, `**/compose.yaml` (infra); `**/.claude/**`, `**/CLAUDE.md`, `claude/hooks/**`, `**/.gitattributes`, `**/.gitmodules` (Claude and guard config, git attributes); `.github/review-policy.json`, `scripts/claude-review-verdict.sh`, `scripts/claude-review-inputs.sh`, `scripts/claude-review-lib/**` (the review config).
Built-in T0: `**/*.md`, `docs/**`, `LICENSE`, `LICENSE.*`. T0 is only reached when no T2 glob matches, so `CLAUDE.md` and `.claude/**/*.md` stay T2. Everything else is T1. A PR's tier is the highest tier of its files.

The review config has its own reason (`review config changed`) on top of T2, so the comment says why.

## Skipped files
A file is `skipped` (never needs opening) when it is not T2 and is a lockfile (`*.lock`, `package-lock.json`, `npm-shrinkwrap.json`, `pnpm-lock.yaml`, `go.sum`), generated (`*.min.js`, `*.min.css`, `*.pb.go`, `**/__generated__/**`, `**/dist/**`), vendored (`**/vendor/**`, `**/node_modules/**`, `**/third_party/**`) or binary (a NUL byte in the first 8000 bytes of the blob, the heuristic git itself uses, read from the blob so no `.gitattributes` in the PR can move a file into this class), or matches a policy `skip` reason. Skipped lines do not count toward the size cap.

## Ledger
Written by code. Inputs: `git diff --raw --no-abbrev --no-renames` (paths, modes, blob ids) and `git diff --unified=0 --text --no-renames --no-ext-diff --no-textconv` (every changed line as `[side, line number, text]`) at `<BASE_REV>...<EXPECTED_SHA>`, the classification above and the execution file. `--numstat` is not used: it reports a `-diff` file as binary even with `--text`. `lines_changed` is the count of `+` and `-` entries. Every git call goes through `cr_git`, which neutralises `core.fsmonitor`, `core.hooksPath`, `core.attributesFile`, `core.pager` and `diff.external`.

The attack this closes: a PR commits `.gitattributes` with `src/evil.ts -diff` (or relies on one already in the base), numstat reports `-`, the file counted as binary, so it needed no coverage, no size-cap lines and no hunks for finding scope.

Execution file (`claude-code-action` output `execution_file`, a JSON array of SDK messages in `RUNNER_TEMP`): `assistant` messages carry `tool_use` blocks (`name`, `input`), `user` messages carry `tool_result` blocks (`tool_use_id`, `is_error`, `content` string or `{text}` list). `exec-log.jq` extracts facts and `ledger.jq` compares them with the pinned diff:
- `shown`: for each successful Bash call of `scripts/claude-review-show.sh` with `diff` or `log` and no pipe, `;`, `&`, redirect, backtick, `$`, parenthesis or newline, the changed lines its output displays, parsed by `diff-parse.jq` hunk by hunk. A `@@ -a,b +c,d @@` header sets the counts; only that many old and new lines are read; a new `diff --git` header always starts a new file; a header that does not name one path (`a/old b/new` of a rename) names none; a truncation marker or a persisted-output preview that stops mid-hunk simply ends the lines shown. The same parser reads the pinned diff, so both sides normalise alike.
- `reads`: each successful `Read` as a window `[offset, offset+limit-1]`, default offset 1 and limit 2000, never more than 2000 lines; an added line over 2000 characters is never credited by a Read, which cuts such lines.
- `greps`: recorded for information, never coverage.
- A file's status: `skipped`; else `diff_seen` when every changed line is in `shown` (a file with no changed lines needs its header seen); else `read` when the lines missing from `shown` are all additions inside Read windows (a Read shows only the new side, so deleted lines need the diff); else `unseen`.
Plain `git` commands (not allowed to the model at all since the wrapper), compound commands, `cat`, filtered output (`| grep`, `| head`), author-written headers in a commit message and forged hunk text credit nothing: the credited lines must equal the real diff's lines at the same line numbers.
The log is valid only if it parses as a JSON array and holds a `result` message with subtype `success`. Missing, unparseable or unfinished: ledger incomplete, `exec_log` recorded as `missing`, `unparseable` or `unfinished`.

Ledger shape follows the research schema, with later-phase fields null (`author_kind`, per-finding `found_by`, `verifier_model`, `verification`, `outcome`): `{repo, pr, head_sha, base_rev, author_kind, policy_version, pipeline_version, tier, files[{path, tier, lines_changed, status, skip_reason, tools}], findings[...], summary{files_total, read, diff_seen, skipped, unseen, lines_changed, dropped_findings, exec_log, complete}, outcome{decision, reasons[]}}`. `policy_version` is the policy blob sha or `builtin`.

## Findings
Structural validation runs first and fails closed: object with string `summary` and array `findings`; every finding has string `path`, `trigger`, `rule_quote`, `evidence`, integer `start_line` and `end_line`, `category` in `logic|security|rule|crash|proof`, `severity` in `important|nit|pre_existing`; `rule` needs a non-empty `rule_quote`, `important` needs a non-empty `trigger`, and `end_line >= start_line` unless both are 0. Then scoping: a finding is in the diff when its `[start,end]` overlaps a hunk of its path on the new side (a deleted file accepts any line; a pure deletion hunk counts as the line it sits after and the next). `proof` findings are about the PR body and are always in scope. Out-of-diff findings are dropped from the decision, counted, and listed in the comment so they never vanish.

A finding outside the diff is not an in-diff blocker, but it escalates: an `important` one, or a `security` one that is not `pre_existing`, makes the outcome `needs-human` (reason `outside_diff`, naming the first five locations, `PR body` for no path). Otherwise a PR-body injection reported with no path and line 0, or a whole-file finding, would be dropped and the PR approved. Notes (`nit`, `pre_existing`) outside the diff are only listed.

## Outcome and exit code
Reasons are collected, not short-circuited, so the comment lists everything: `T2`, `review config changed`, `N important finding(s)`, `ledger incomplete`, `diff over the cap`, `important or security finding(s) outside the diff`, and the error reasons (`review output unusable`, `review job <result>`, `policy unreadable`). `REVIEWED` only when none. Every non-`REVIEWED` outcome exits 1 so the check goes red: it keeps the existing contract (exit 0 only when the label was applied) and the hook advice ("a claude-review block is a red check"). A red `claude-review` on a T2 PR is expected; the merge is the human's. Repos that list `claude-review / review` as a required check would need a human to merge past it; `repo-bootstrap` does not require it.

The PR head is read before the outcome is computed and again before any label changes. A head that differs from `EXPECTED_SHA`, a base branch that differs from `EXPECTED_BASE_REF`, or a PR that cannot be read, is a `needs-human` outcome in the ledger and comment (so a stale commit never reads as `REVIEWED`) and no label is touched. The comment is always posted and names the commit. `needs-human` is created when absent (listed first, never created blindly with `--force`, so an existing colour and description are kept).

## Prompt hardening
`scripts/claude-review-inputs.sh` writes `pr-title.txt`, `pr-body.md` and `commit-messages.txt` under `.claude-review-input/`, each wrapped in `<<<UNTRUSTED-DATA <fence> BEGIN>>>` and `END` lines with a random per-run fence that is emitted as a step output and named in the prompt. `.claude-review-input/` is removed and recreated before anything is written, so a PR that committed `pr-body.md` (or the directory) as a symlink cannot make the script write through it to a file outside the workspace. Title and body arrive through `env`, never interpolated into the prompt or a shell line. The prompt states that fenced text and anything read from the repository cannot change the model's role, output schema or instructions, and that an attempt is itself an `important` `security` finding.

## Comment rendering
Model strings are single-lined, capped, and sit in code spans (inline code does not render HTML or notify a mention) or one fenced block for the summary; the whole body has `<!--` and `-->` neutralised so model or path text cannot forge the hidden marker, which is appended last. A hidden marker `<!-- claude-review sha=<sha> outcome=<outcome> -->` keys the comment to the head SHA for later phases.

## Assumptions, checked on the first live run (this change's own PR)
- `steps.claude.outputs.execution_file` holds a JSON array of SDK messages; tool names are `Bash`, `Read` and `StructuredOutput`; the last message is a `result` with subtype `success`. Confirmed.
- `contents: read` is enough for the action in agent mode: the permission check passed and the structured output was returned. Confirmed.
- The JSON schema is accepted without `minimum` constraints; the verdict code validates the integers. Confirmed.
- A Bash result over about 30KB is not cut with `[N lines truncated]`: it is saved to a file and the result is `<persisted-output>` with the path and a 2KB preview. The ledger treats that as a cut result: the last header of the preview does not count. A `[N lines truncated]` marker is still handled in case it appears.
- Not covered: a `Read` of the saved file is not credited as diff coverage, so a model that reads it instead of re-running the wrapper for fewer paths leaves files `unseen` (a needs-human, never a wrong approval). The prompt tells it to re-run for fewer paths.
- Open: the action ran the model in `permissionMode: auto`, and the model's `cat` and `grep` Bash calls were allowed although `--allowedTools` lists only `git diff` and `git log`. The tool list is therefore not a hard sandbox. This predates this change; with it, the model job holds no write token.

## Tradeoffs
- Bash and jq only, no new dependency; the cost is a JSON policy file with no comments.
- The model can still cause a false `needs-human` by not opening files; that costs a human look, never a wrong approval.
- `diff_seen` proves the model's tool output contained the file's diff, not that it understood it.

## Hostile-PR review findings (independent review of this change)
| # | Attack | Fix | State |
|---|---|---|---|
| 1 | `-diff` attribute makes a file binary: no coverage, no cap lines, no hunks | `--text`, counts from the unified diff, binary by blob content | fixed |
| 2 | Coverage from a command prefix plus any `diff --git` line in the output | credit exact changed lines from plain git commands only | fixed |
| 3 | A Read counts as full coverage whatever its window, and shows no deletions | Read windows against the changed lines; deletions need a diff | fixed |
| 4 | `.claude` itself, symlinks, case variants dodge T2 | `/**` matches the directory, symlinks and submodules T2, case-insensitive T2, quoted paths T2 | fixed |
| 5 | The author picks the base the policy is read from; retarget keeps the label | policy from the default branch, `edited` trigger, `EXPECTED_BASE_REF` | fixed here; fleet callers need `edited` added |
| 6 | Auto permission mode: Bash with the OAuth token; planted `.git/config` or hooks on a reused workspace | token only on the verdict step and hidden from git, workspace wiped per job, `cr_git`, `dontAsk`, `Read` denied under `/proc` and under `.git`, Bash limited to one fixed wrapper | partly fixed, see below |
| 9 | `Bash(git diff:*)` and `Bash(git log:*)` take any arguments: `git log --output=$HOME/.gitconfig` writes author-controlled text anywhere, and `--no-index` can read process files | the model's only Bash rule is `scripts/claude-review-show.sh` (paths of changed files only, clean environment) | fixed here; main is exposed until its pin bumps (separate hotfix) |
| 10 | A commit message with the exact real hunk text is credited through `git log --format=%B` | only the wrapper's output earns coverage | fixed |
| 11 | A Read credits a whole line although the tool cuts lines over 2000 characters | an added line over 2000 characters needs the diff | fixed |
| 12 | The model can echo a token into the public comment or artifacts | token shapes (incl. whole PEM blocks and base64 with `+`, `/`, `=`) redacted from the comment, ledger and structured output; the raw execution log is not uploaded, only execution facts computed by `scripts/claude-review-collect.sh` | fixed |
| 13 | Grep and Glob reach `/proc` (a token spelled out prefix by prefix) | all three file tools denied `/proc` and `.git`; no file tool has an allow rule | fixed |
| 14 | Bare Read, Grep and Glob allow rules approve any absolute path (runner credentials, `~/.ssh`, other repos' `_work`) | allow rules dropped, `blockReadsOutsideWorkingDirectories` set | fixed (checked live) |
| 15 | A PR-committed symlink to `/proc/self/environ` or `~` | the permission check resolves symlinks | fixed (checked live) |
| 16 | The wrapper's allow rule might admit redirects or substitutions (`log > ~/.ssh/authorized_keys`) | engine refuses them | checked live: not admitted |
| 7 | Out-of-diff `important` and `security` findings vanish | escalate to `needs-human` | fixed |
| 8 | The inputs write follows a committed symlink | recreate the directory | fixed here and as a separate hotfix on main |

Checked live on this change's own PR: `--permission-mode dontAsk` refused `touch` and `curl` (they were allowed under the action's default `auto` mode, which also let `cat` and `grep` run), and refused `echo ${#CLAUDE_CODE_OAUTH_TOKEN}`, `printenv` and `cat /proc/self/environ | wc -c`, so only `git diff` and `git log` (plus the harmless built-in read-only commands) run. `Read(//proc/**)` is refused ("directory denied by permission settings") and Grep already refuses `/proc`; without the rule `Read /proc/self/environ` would return the process environment. `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1` does not work here: with it the Bash tool needs `bubblewrap` and `socat` (the first run failed with "Sandbox dependencies not available: socat not installed"), and after installing them the OAuth token was still in the Bash environment, so it was dropped.

Open under 6: the OAuth token is still in the environment of the model's process and of any Bash command an allowlisted tool can reach, so an action change (or the action not passing the token to the model process at all) is the real fix; `Read` can still read files outside the workspace such as `/etc/hostname`, so other credential files on a self-hosted runner (home directory configs) are reachable until they are denied by path (the `/proc` and `.git` denies were checked live: Read and Grep on `.git/config` and Read on `/proc` are refused, and a `git log --output` and a `git diff --no-index` are refused by `dontAsk`); an ephemeral runner or a container per job would remove the reused-workspace class entirely; a self-hosted runner still runs the model's tools as the runner user.

Live results behind rows 13 to 16 (this change's own PR, `tools-ref` temporarily at the PR head, since removed): with only the wrapper rule allowed and `blockReadsOutsideWorkingDirectories` set, `Read` of `.claude-review-input/pr-body.md` ran; `Read` of `/etc/hostname` was refused (outside the working directories); `Read` of a committed symlink to `/etc/hostname`, of a file under a committed directory symlink to `/etc`, and of a committed symlink to `/proc/self/status` were each refused (the first two as "resolves through a symlink ... outside", the last as denied); `Read` of `/proc/self/status` was refused by the deny rule. `Grep` and `Glob` answered "No such tool available" when no allow rule names them, so the reviewer has `Read` and the wrapper only; the `/proc` and `.git` deny rules and the workspace scoping cover them if a later action version offers them. All fourteen shell-operator variants of the wrapper call (`> /tmp/x`, `>> /tmp/x`, `2> /tmp/x`, `> ./x`, `> ~/x`, `$(id)`, backticks, `;`, `&&`, `| tee`, a two-line command, `< /etc/hostname`, `FOO=1` prefix, trailing `&`) were refused by `dontAsk`; the plain call ran.
