# Config and CI

Settings templates, CI workflows and other repo files. [Back to the catalogue](REFERENCE.md).

- [CI workflows](#ci-workflows)
- [Settings and templates](#settings-and-templates)
- [Other files](#other-files)

---

## CI workflows

### `ci`

Runs the tests, checks and installs on every PR.

| When it runs | Pull requests and pushes to `main` |
|---|---|
| **Disable** | Not optional |
| **Source** | [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) |

<details>
<summary>Details and examples</summary>

- Shell syntax check.
- `tests/run-all.sh` (parallel, `JOBS` suites at a time: the core count on Ubuntu, 4 on the 3-core hosted macOS runner, which also stops Spotlight indexing first, 5 on the Mini) on Ubuntu and macOS: every `tests/*_test.sh`, plus the wanderlog, backlog and tighten suites.
- The hosted Ubuntu leg runs the suites in three parts when the macOS leg runs in two and in four parts otherwise, the macOS leg in two (none for a prose-only pull request, one for a scoped one; see below), one job each (`shard (ubuntu-latest 1/3)` to `3/3`, or `1/4` to `4/4` with no macOS part or one; the macOS parts take longer, so the third part costs no wall time and a full run holds one hosted job fewer under the org's concurrency cap; `shard (macos-latest 1/2)`, `2/2`; the two on the Mini run at once on `mini-1` and `mini-2`, so 2 x `JOBS=5` use its 10 cores once). `run-all.sh --part <i>/<n>` deals the suites out longest first by the seconds in [`tests/suite-seconds.Linux.txt`](../tests/suite-seconds.Linux.txt) on Linux and [`tests/suite-seconds.txt`](../tests/suite-seconds.txt) on macOS (the file for `uname -s` when it exists, else the plain one; `SUITE_SECONDS=<file>` wins; a suite with no line counts 5, so a new test needs no edit), launches each part's suites in the same order (highest recorded seconds first, ties by name), and a `static` job runs the tree-wide checks once (shell syntax, `--check-parts 4`, `--check-parts 3` and `--check-parts 2`, which fail unless the parts are exactly the `--list` set, and the changelog fragments; macOS part 1 also runs the shell syntax check with the macOS bash, 3.2 on hosted runners). The required checks `test (ubuntu-latest)` and `test (macos-latest)` are a hosted job that needs `static` and every shard and fails unless all succeeded; because it needs the whole matrix, one red shard turns both red once all shards have finished, and the shard job names the culprit. `tests/ci_workflow_test.sh` checks the matrix rows and `tests/run_all_parts_test.sh` the split.
- The macOS leg runs on the owner's Mac Mini (`mini-1`, labels `self-hosted, macOS, ARM64, mini`, an unprivileged `ci` user with no sudo) for merge queue groups and pull requests that a user opens from a branch of this repository, because GitHub's macOS arm64 pool queues and drops jobs. A push to `main` runs its full macOS set on hosted `macos-latest` (free for a public repository, 30-minute job limit): the full set is the largest single use of the Mini's cores, and nothing gates on the push run, so a hosted Mac that GitHub fails to supply turns `main` red with no test failure instead of dequeuing a pull request. A fork's pull request, a Dependabot or other bot pull request, and a pull request whose head repository or author cannot be read are routed to hosted `macos-latest`. That routing is not a security boundary: on `pull_request` GitHub runs the pull request's own copy of the workflow, so a fork can point its `runs-on` at the Mini. The boundary is the repository setting "Require approval for all external contributors" plus a job-started hook on the Mini that refuses any job that is not a push to `main`, a merge queue group of `main` or a same-repo pull request of `ci.yml` (`mac-mini-setup`, separate); read [Approving a fork PR run](operations.md#approving-a-fork-pr-run) before approving anything. The shard jobs are named `shard (<os> <part>/<parts>)`; the hosted `test (<os>)` jobs that need them keep the required checks `test (ubuntu-latest)` and `test (macos-latest)`. On the Mini a step gives the job a fresh `TMPDIR` in the runner user's per-user temp directory (not under `/Users/ci`, which `team-security` refuses as a scratch directory; a last step removes it) and moves the npm and uv caches into `RUNNER_TEMP` (the runner empties it after each job), and the drive runtime lives in `$RUNNER_TOOL_CACHE/dnw-drive`, which survives jobs, so the Mini restores and saves no drive runtime cache (hosted runners keep it under `RUNNER_TEMP` and the cache, keyed per runner environment and architecture). While the Mini is offline the macOS shards wait for a runner, and both required checks wait with them (they need the whole `shard` matrix); reverting the `runs-on` line of the `shard` job puts the macOS rows back on `macos-latest`. `tests/ci_workflow_test.sh` checks the names, the routing for each event and author, that no other workflow line names the self-hosted label, and the sudo step.
- A push to `main` does not repeat what its merge group just passed. The `dedupe` job (push only, hosted) runs [`ci-push-dedupe.sh`](scripts.md#ci-push-dedupesh), which asks the API for a `merge_group` run of `ci.yml` on the pushed SHA and skips the `static` job, the `shard` jobs and the two `test (<os>)` jobs only when both `test (ubuntu-latest)` and `test (macos-latest)` succeeded in it. A scoped or prose-only merge group run (it has no `shard (macos-latest 1/2)` and `2/2` job, which the dedupe also requires, as does a group the tree dedupe skipped), a commit that reached `main` another way, a red or missing merge group job, an API error, or a `main` that does not yet hold the Linux drive runtime cache for the pushed lockfile (only a run on `main` saves a cache every branch can restore) runs the tests as before. The skipped jobs conclude `skipped`, so the push run is green; nothing requires those checks on a push to `main` (the ruleset gates pull requests and merge groups, where the tests always run). `public-safety`, `windows` and `gitleaks` still run on every push.
- A merge group does not repeat what a pull request already passed on the same tree. On a pull request that ran the full suite on both OSes (not the touched-suites scope), the ubuntu `test` entry uploads the artifact `tested-tree-<tree>`. On a merge group `dedupe` runs [`ci-tree-dedupe.sh`](scripts.md#ci-tree-dedupesh) for the group commit's tree and skips `plan`, `static` and the shards on a hit from an own-repository pull request run whose two `test` jobs passed; `test (<os>)` still runs and succeeds, so both required checks report. A group of several pull requests, a moved base, a scoped pull request, a fork or an API error runs the tests.
- On a pull request the macOS leg runs only the suites the pull request touches; everything else runs the full suite. The `plan` job runs [`ci-plan.sh`](scripts.md#ci-plansh) on the changed paths (the merge commit against the base it was merged onto), which wraps [`ci-touched-suites.sh`](scripts.md#ci-touched-suitessh): a prose-only pull request gets no macOS shard, a scoped one a single part `1/1`, and CI files or `full` the two parts; `Tests` runs `tests/run-all.sh --only <list> --part <i>/<n>`. The Ubuntu leg always runs all of `tests/run-all.sh`. A merge queue group is planned the same way from its whole diff against its base (`merge_group.base_sha`, so every pull request in the group counts), and anything the mapping cannot place, an empty or failed diff, a missing base, or a changed CI script or workflow gives the full plan. The push to `main` always runs the full macOS set, so a Mac-only failure outside the suites a group touched shows on `main` minutes after the merge, not before it, but only if it also fails on hosted macOS: a failure only the Mini's image produces in an untouched suite now shows only on a later pull request or merge group that touches that suite, and an older push run that has not finished is cancelled by the next push (workflow group `ci-${{ github.ref }}`), so a burst of merges needs about one full run and a red one may belong to any merge in the burst ([how to find it](operations.md#merge-queue)), and a red full run there is visible only as a failed `ci` run on `main` (no separate alert). `ci-push-dedupe.sh` only skips that push when the merge group run has both full macOS shards (`shard (macos-latest 1/2)` and `2/2`) green, which only a full plan creates, so a scoped Mac pass in the group never counts as a full one. A list of `full` runs all of `tests/run-all.sh` on both legs. Shared code (`bin/team-lib.sh`, any sourced library, a test helper or fixture, the runner, `ci.yml`, the installers) and a file no suite names run everything. The narrowing is in the matrix, not a job condition, so `test (ubuntu-latest)` and `test (macos-latest)` still report on every pull request and merge group (a matrix job skipped by an `if` would report once under the unexpanded name and never satisfy the ruleset). `tests/ci_workflow_test.sh` checks that `Tests` passes the list as one quoted argument from an environment variable and that the job's own `if` reads neither `matrix` nor the event; `tests/ci_plan_test.sh` checks the plan.
- Changelog fragment check and the public-safety check.
- A Windows install into a throwaway home, and gitleaks.
- Pinned action SHAs, read-only token.
- Add `tests/<x>_test.sh` and CI runs it with no workflow edit. `tests/ci_discovery_test.sh` fails if `ci.yml` lists individual tests.
- Secret `PUBLIC_SAFETY_DENY_LIST` is optional. Required checks come from `repo-bootstrap` (`BOOTSTRAP_CHECKS`).

</details>

### `pr-size`

Fails a PR over 500 code lines or 1000 test lines, so review happens on pieces a person can read before CI spends a run on each.

| When it runs | Pull requests opened, synchronize, reopened, labeled, unlabeled |
|---|---|
| **Disable** | Delete the workflow |
| **Source** | [`.github/workflows/pr-size.yml`](../.github/workflows/pr-size.yml), [`.github/workflows/pr-size-check.yml`](../.github/workflows/pr-size-check.yml), [`.github/pr-size.conf`](../.github/pr-size.conf) |

<details>
<summary>Details and examples</summary>

- Runs [`bin/pr-size`](scripts.md#pr-size) on `ubuntu-latest` (a few seconds). A separate workflow, not a `ci` job, so adding the label re-runs only this check and never the macOS tests.
- The `large-pr` label overrides either limit; the check prints the count and how to override either way. Only adding or removing `large-pr` reruns the check; any other label (`REVIEWED`, `needs-human`) skips the job, so it is never pending. The Comment check workflow does the same for `comments-ok`. The real check is `pr-size / check`: `pr-size.yml` is a thin caller job named `pr-size` that calls `pr-size-check.yml`, so a skipped caller run is a separate check and never replaces an earlier failing `pr-size / check` result in the merge gate.
- `.github/pr-size.conf` holds `limit`, `test_limit`, `label`, one `test <glob>` per test-only path pattern and one `exclude <glob>` per line for generated files and fixtures. `changelog.d/*` and `openspec/changes/*` are always excluded. The check reads it at the PR's base commit and the file is on the review policy's `human_floor` with the workflow and `bin/pr-size`, so a PR cannot widen its own limit and an edit to any of them needs a human.

</details>

### `claude-review`

Reusable workflow: Claude reviews the PR read-only and returns findings; code, not the model, decides whether `REVIEWED` is applied.

| When it runs | Called on `pull_request` opened, synchronize, reopened, ready_for_review, edited |
|---|---|
| **Disable** | Delete the caller (`.github/workflows/review.yml`) in that repo |
| **Source** | [`.github/workflows/claude-review.yml`](../.github/workflows/claude-review.yml) |

<details>
<summary>Details and examples</summary>

Five jobs. The last two run only when the policy's `second_check.mode` is `shadow` or `enforce` and the first pass hands a plan to the second check; the planner can still return `skip` (for example when the first pass approved, or a hold cannot be resolved), and then the first pass decides as usual. `enforce` without a passing adversarial record for the second-check configuration runs as `shadow`:

1. `gate` (`pull-requests: write`): removes `REVIEWED` and `needs-human` if present on every run (a push, a retarget or an edit), then skips forks, drafts and PRs without the secret (Dependabot). A human labels those.
2. `analyze` (`contents: read` only, no `GH_TOKEN`): wipes the workspace, checks out the PR head and a trusted copy of the review scripts from `tools-ref`, removes the PR's `.claude` directories, `.mcp.json` and `CLAUDE.local.md` (Claude also runs with `--setting-sources user`, so a PR cannot add hooks, allow rules, MCP servers or local memory), saves the PR title, body, commit messages and the list of changed files to fenced files (the prompt requires every listed file, prose and docs included, to be shown before Claude answers), and runs Claude read-only: the one allowed command is [`claude-review-show.sh`](scripts.md#claude-review-showsh), which takes only changed file paths (no `git` rule: `git log --output=<file>` would write files), plus `Read` inside the workspace (max 30 turns; `--permission-mode dontAsk` makes the allow list real, there is no allow rule for any file tool, and `blockReadsOutsideWorkingDirectories` makes `Read` refuse anything outside the workspace, symlinks that resolve outside included; Grep and Glob are not offered, and are denied `/proc`, where the process environment lives, and `.git`, where the action keeps its token, in case they return). Claude returns `{summary, findings[]}` and no verdict. [`claude-review-collect.sh`](scripts.md#claude-review-collectsh) then writes two small files, the redacted findings and the execution facts, and only those are uploaded (for one day); the raw execution log is never kept.
3. `review` (`pull-requests: write`; runs even when `analyze` failed): wipes the workspace, then runs [`claude-review-verdict.sh`](scripts.md#claude-review-verdictsh) from `tools-ref`, which posts one comment and applies `REVIEWED` or `needs-human`, then uploads `ledger.json` as artifact `claude-review-ledger-<head sha>`. When the policy asks for a second check, it also writes a plan of the files and chunks the first pass could not settle. When the plan is in `enforce` mode, the next two jobs make the decision and the verdict script applies no label; in `shadow` mode the verdict script still applies the label itself. In `enforce` mode the first pass still applies `REVIEWED` itself when it approves.
4. `second-analyze` (read-only, like `analyze`): reviews the plan's chunks in batches, at most four at a time, each batch with the same read-only wrapper. A chunk is printed by `claude-review-show.sh chunk <id>` from the pinned diff, never from the plan's text.
5. `second-check`: [`claude-review-second-check.sh`](../scripts/claude-review-second-check.sh) verifies the plan digest, merges the batch findings and decides in code. In `shadow` mode it posts a "would decide" comment, sends the owner DM when it would approve and changes no label. In `enforce` mode it applies `REVIEWED` or `needs-human`; an approval needs the owner DM to go out, or the label is rolled back. A missing plan or batch artifact is `needs-human`.

The model job has no write token (a trusted `SessionStart` hook also takes the action's token out of the checkout's origin URL for the session): the action stores its token in the checkout's git config, where the model's `Read` can see it, so that token is read-only. Only trusted code from `tools-ref` posts comments and labels.

`REVIEWED` only when all hold, otherwise `needs-human` and the reasons in the comment:

- the risk tier is not T2 ([policy file](#review-policyjson) below)
- no finding in the diff has severity `important`
- every changed line of every file, except lockfile, generated, vendored and binary ones, was shown by the reviewer's `claude-review-show.sh diff`/`log` output or, for added lines (not over 2000 characters), inside a Read window (the ledger is built from the execution file, not from the model's report; piped, chained or filtered commands and a preview of output saved to a file count only for the lines they actually show, so the reviewer runs `git diff --text --no-renames` per few paths)
- the diff is at most `max_changed_lines` (default 2000) outside skipped files
- the PR changes none of the review workflow, review scripts or policy file
- the PR head still equals the commit that was reviewed and its base branch is the one the run started on

Findings are `{path, start_line, end_line, category, severity, trigger, rule_quote, evidence}`. Categories: `logic`, `security`, `rule`, `crash`, `proof` (the PR body's `## Proof` must be real output, not "tested locally"; excusing comments are `rule` findings). Severities: `important` blocks, `nit` and `pre_existing` are listed. A finding outside the diff is listed in the comment and, when `important` or a `security` one that is not `pre_existing`, needs a human. A malformed result, a failed model job, a missing or unparseable execution file or an unreadable policy fails closed.

| Label | Meaning |
|---|---|
| `REVIEWED` | Applied by the script only; removed on every push |
| `needs-human` | Not auto-approved; created on first use, removed on every push |

- An applied `REVIEWED` exits 0, and so does a `needs-human` outcome caused only by policy (T2, review-config change, human-floor file): `claude-review / review` is green and a human merges. Findings, coverage gaps, large diffs and errors exit 1, so a red check is always a real problem.
- The comment shows the outcome, tier, coverage (`41/43 files covered, 12 read; 2 skipped: lockfile, fixture`), reasons, findings and findings outside the diff, with model text in code spans.
- `ledger.json` records per file `path`, `tier`, `lines_changed`, `status` (`skipped`, `diff_seen`, `read`, `unseen`), plus findings and a summary.

| Setting | Meaning |
|---|---|
| Secret `CLAUDE_CODE_OAUTH_TOKEN` | From `claude setup-token` |
| Optional secrets `DISCORD_BOT_TOKEN`, `DISCORD_OWNER_ID` | Both are needed for the owner DM. In `enforce` mode `REVIEWED` is applied first, then the DM is sent; if the DM fails, the label is rolled back to `needs-human`. With either secret unset, enforce mode never applies `REVIEWED` and ends `needs-human`, so it needs both. Shadow mode sends the DM when it would approve and carries on without it |
| Input `runs-on` | JSON, default `"ubuntu-latest"`; keep it for public repos |
| Inputs `model`, `max-turns`, `tools-ref` | Model, turn cap (default 30), trusted ref for the review scripts and the diff wrapper (default `main`) |

If the repo restricts allowed actions, allow `anthropics/claude-code-action@*`; `actions/upload-artifact` and `actions/download-artifact` are GitHub-owned. Enabling it in a repo: [operations.md](operations.md#claude-review).

</details>

### `review-policy.json`

Optional per-repo risk policy for `claude-review`, read from the repository's default branch.

| When it runs | Read by the `review` job at `origin/<default branch>`, never from the PR head or the base branch the author chose |
|---|---|
| **Disable** | Delete the file; the built-in defaults apply |
| **Source** | Defaults: [`default-policy.json`](../scripts/claude-review-lib/default-policy.json); this repo's own: [`.github/review-policy.json`](../.github/review-policy.json) |

<details>
<summary>Details and examples</summary>

Path in the caller repo: `.github/review-policy.json`. JSON, because the scripts have no YAML parser.

```json
{
  "max_changed_lines": 2000,
  "t2": ["services/ledger/**"],
  "t0": ["handbook/**"],
  "skip": {"fixture": ["**/fixtures/**"]}
}
```

- `t2`, `t0` and `skip` add to the built-ins and never remove from them: the file can tighten the policy, not loosen it. `max_changed_lines` replaces the default. Unknown keys, wrong types or invalid JSON fail closed with `needs-human`.
- Globs: `*` and `**` both cross `/`; a leading `**/` also matches the repo root; a trailing `/**` also matches the directory itself. T2 globs ignore case (`.Claude/`, `Claude.md`); T0 and `skip` do not. T2 wins over T0, everything else is T1. Any symlink or submodule in a PR, and any path git quotes (a control character in the name), is T2. A PR's tier is its highest file tier.
- Built-in T2: `auth`, `oauth`, `session(s)`, `token(s)`, `crypto` and `jwt` paths or file names; `payment(s)`, `billing`, `stripe`; `migrations/**` and `*.sql`; `.github/workflows/**` and `.github/actions/**`; `terraform/**`, `*.tf`, `*.tfvars`, `infra/**`, `Dockerfile*`, `docker-compose*.yml`, `compose.y(a)ml`; `.claude/**` at any depth, `CLAUDE.md`, `claude/hooks/**`, `.gitattributes`, `.gitmodules`; the review policy, workflow and scripts.
- `second_check` in a repo policy may hold only the key `mode`: `off`, `shadow` or `enforce` (the shipped default is `shadow`). Any other key or value fails closed with `needs-human`. The chunk and batch limits, `resolvable` and the model are built-in defaults in [`default-policy.json`](../scripts/claude-review-lib/default-policy.json) that a repo cannot override.
- Built-in T0: `**/*.md` (not `CLAUDE.md`), `docs/**`, `LICENSE*`.
- Built-in skip reasons: `lockfile`, `generated`, `vendored` and `binary`. A T2 file is never skipped.
- `land_allow`, `owner_only`, `owner_only_branches`, `first_party_owners` and `approvers` (arrays of strings) are read by the [`land`](skills.md#land) skill, accepted here and left out of the merged policy. `owner_only` makes a path tier hold, `human_floor` (merged into the review floor) makes it tier veto, `owner_only_branches` makes a head branch tier veto. `land_allow` and `first_party_owners` are validated and have no effect.
- `approvers` lists the GitHub logins whose intent-card replies (`go`, `no`, `veto`, `yes`) land accepts. There is no default: with no `approvers` key, or an empty list, a veto or hold PR answers `NEEDS-OWNER` and no reply counts. Agents, `gh` and ori-bot all post as the owner's own GitHub login, so a reply by that login proves nothing, and land refuses a policy that lists the login `gh api user` returns. Name a GitHub App bot login (`<app>[bot]`) that only ori-bot can post as, for example `"approvers": ["ori-bot[bot]"]`, so only a reply relayed through that app counts as the owner's. Land reads the policy from the PR's base branch, so a PR cannot add itself as an approver.
- A PR that changes the review workflow, scripts or policy file always gets `needs-human`, even if every other rule passes.
- This repo's own policy adds `claude/settings.example.json` (deny rules), `claude/rules.d/**`, `claude/skills/**`, `claude/commands/**`, `claude/agents/**`, `bin/**`, `home/**`, the installers (`install.sh`, `install.ps1`, `scripts/install-manifest.sh`, `scripts/overlay-lib.sh`) and `.github/dependabot.yml` to T2, since they steer or run with what an unattended agent may do on the owner's machine.

</details>

### `review`

This repo's own caller of `claude-review`.

| When it runs | Same PR events |
|---|---|
| **Disable** | Delete the file to stop self-review |
| **Source** | [`.github/workflows/review.yml`](../.github/workflows/review.yml) |

<details>
<summary>Details and examples</summary>

- `uses: ./.github/workflows/claude-review.yml`, so no pin is needed. Job-level fork guard.
- Every PR here gets the review and label automatically.

</details>

### `dependabot`

Keeps the SHA-pinned GitHub Actions current, so old pins don't break when GitHub retires a Node runtime.

| When it runs | Monthly; one grouped PR for all actions |
|---|---|
| **Disable** | Delete the file |
| **Source** | [`.github/dependabot.yml`](../.github/dependabot.yml) |

<details>
<summary>Details and examples</summary>

- Ecosystem `github-actions` only. Updates keep the pin-by-SHA style with a version comment.
- PRs go through CI and `claude-review` like any other; merge them on `REVIEWED` and green.
- The `claude-review` secret `CLAUDE_CODE_OAUTH_TOKEN` comes from `claude setup-token`, which lasts one year. Renew it before it expires or reviews fail and nothing gets `REVIEWED`.

</details>

### `claude-review-caller.yml` (example)

Template to copy into another repo as `.github/workflows/review.yml`.

| When it runs | Not run here; it is a template |
|---|---|
| **Disable** | Not installed |
| **Source** | [`examples/claude-review-caller.yml`](../examples/claude-review-caller.yml) |

<details>
<summary>Details and examples</summary>

- Calls this repo's reusable workflow pinned at `@<40-hex SHA>`, with `tools-ref` set to the same SHA.
- Placeholders `__SHA__`, `__SHORT__`, `__RUNS_ON__` are filled by `repo-bootstrap --review`.
- Job-level fork guard, `contents: read` and `pull-requests: write`.
- Setup: create a `REVIEWED` label, set the secret, run `repo-bootstrap owner/repo --review`.
- Private repos pass `runs-on` as their runner label: `repo-bootstrap` picks the repo's single `nuc-*` label, else the shared org label `'["self-hosted","nuc"]'` (deploy jobs use `nuc-deploy`). Public repos drop the line.

</details>

---

## Settings and templates

### `settings.example.json`

The wiring for every hook, plus permissions, statusline, sandbox and auto mode examples.

| When it runs | Not installed. Merge `hooks`, `permissions` and `statusLine` into `~/.claude/settings.json` by hand |
|---|---|
| **Disable** | Remove any hook entry to disable that hook |
| **Source** | [`claude/settings.example.json`](../claude/settings.example.json) |

<details>
<summary>Details and examples</summary>

| Section | Holds |
|---|---|
| `permissions.deny` | rm, sudo, push to main or master, force push, `--admin` merge, edits to settings and the dial, sending mail through the claude.ai Gmail connector (`send_message`, `reply`, `forward`; drafts stay allowed) |
| `permissions.ask` | Edits to hooks |
| `hooks` | Every [hook](hooks.md) that needs wiring in settings, including the SessionStart entry for [`team-chief-context`](hooks.md#team-chief-context). Hooks that another hook calls (`stop-typecheck`), that an agent card wires (the chief's and mechanic's hooks) or that the dispatcher wires per run (`team-context-budget`) are not listed.  `autonomy-gate`, `gate-self-merge` and `block-secrets` carry `onFailure: block`, so a crashed guard blocks the call. `go-check` is `async` + `asyncRewake`. `worktree-guard` and `rules-gate` have no `onFailure` |
| `statusLine` | [`pstack-budget-statusline`](scripts.md#pstack-budget-statusline) |
| `sandbox` | OS sandbox with `denyRead` for `~/.password-store`, `~/.gnupg`, `~/.ssh`, and a strict network allowlist |
| `autoMode.environment` | Starts with `$defaults` plus your own lines (user settings only) |

- Replace the placeholder registry domain and `homeserver.local`.
- Keep the deny block if you wire `openspec-autonomy`.
- Write file rules as `Edit(path)`. Claude Code accepts `Write(path)`, `NotebookEdit(path)`, `MultiEdit(path)`, `Glob(path)` and `Grep(path)` but never matches them (it warns at start), so a deny or ask on one guards nothing; `Edit(path)` covers every file-editing tool and `Read(path)` covers Glob and Grep.
- Write a `Bash` prefix as `Bash(cmd *)` or `Bash(cmd:*)`, never both: `:*` only counts at the end of the pattern, so `Bash(scp * host:*)` is a literal prefix that never matches.
- Name a connector tool `mcp__claude_ai_<server>__<tool>` with no parentheses (Claude Code skips an `mcp__` rule that has them).
- `tests/hooks_test.sh` fails on a rule of those kinds in the example.
- A rule you add to your own settings is not checked by that test; `claude` lists the ones it ignores in its start-up warnings.
- For large directories such as `node_modules`, set `worktree.symlinkDirectories` here rather than copying them with `.worktreeinclude`.

</details>

### `$TEAM_CONFIG_DIR/config.json`

Settings for the [software team](team.md). Lives in your private config directory, never in this repo; [`examples/team/`](../examples/team) is the template.

| When it runs | Read by every `team-*` command and both team hooks |
|---|---|
| **Disable** | Not applicable; remove the timers with `team-schedule remove` |
| **Source** | [`examples/team/config.json`](../examples/team/config.json), validated by [`team-lib.sh`](scripts.md#team-libsh) |

<details>
<summary>Details and examples</summary>

`$TEAM_CONFIG_DIR` defaults to `${XDG_CONFIG_HOME:-$HOME/.config}/do-no-work/team`. It also holds `chief.md` (your chief instructions) and `lessons/` (the librarian's files); see [`examples/team/`](../examples/team).

| Key | Default | Meaning |
|---|---|---|
| `owners` | required | GitHub owners searched for `ready` issues and merged PRs |
| `allow_repos` | required | `owner/repo` or `owner/*` entries, case-insensitive. With `allow_topic` set, `["owner/*"]` per owner is enough |
| `allow_topic` | unset | A GitHub topic such as `claude-team`. When set, a repo is also in scope only if it carries that topic and is not archived; see [Choose the repos](team.md#choose-the-repos) |
| `deny_repos` | `[]` | Never dispatched, even when allowed |
| `engine_repo` | required | This repo's fork or clone; never dispatched. The private config repo is also never dispatched |
| `label_actors` | required | Logins whose `ready` label is trusted, and whose merged PRs the librarian learns from |
| `lesson_authors` | unset | Logins, besides `label_actors`, whose merged PRs the librarian learns from. A non-empty array without whitespace in each entry; write each login exactly as `gh search prs --json author` reports it, so an App is `<slug>[bot]` and an `app/<slug>` entry is rejected. Unset: the librarian adds `<slug>[bot]` of the engineer App (`eng_app_id_command` and `eng_app_key_command`); if that lookup fails it logs why and uses `label_actors` alone. Grants no `ready`, role or answer authority |
| `concurrency` | `1` | Engineer runs at once |
| `scheduler` | `auto` | `auto`, `systemd`, `launchd` or `cron` |
| `dispatch_every_minutes` | `10` | Dispatch timer interval |
| `librarian_at` | `02:30` | Librarian time, local `HH:MM` |
| `miner_at` | `03:30` | Miner time on Sundays, local `HH:MM` |
| `context_window_tokens`, `handoff_ratio` | `200000`, `0.6` | An engineer hands off at ratio times window |
| `max_run_minutes` | `90` | A run past this is killed and recorded `failed` |
| `eng_allowed_tools` | `[]` | Replaces the default `--allowedTools` list when non-empty. Keep `Bash(dnw-verify:*)` in a custom list or the engineer cannot make a [verify receipt](team.md#verify-receipts). Keep `Bash(pr-size:*)` too, or the engineer cannot run its pre-PR size check. A repo's [`allow` rules and declared checks](team.md#checks-and-permissions) are added to whichever list is used |
| `eng_env` | `[]` | Environment variable names the engineer receives from the dispatcher's environment, besides the built-in [allowlist](team.md#checks-and-permissions). Exact names, or a prefix with a trailing `*` (`CLAUDE_*`). Trusted: use it for `SSH_AUTH_SOCK` when the host authenticates that way. `GH_TOKEN` and `GITHUB_TOKEN` are always the run's own [App token](team.md#engineer-token), never a value listed here |
| `allow_unsandboxed_checks` | `false` | Owner only, never read from `.claude/team.json`. The engineer and the proof gate's checks run in a sandbox (`bwrap` and `socat` on Linux and WSL2, `sandbox-exec` on macOS) and refuse to run, ending the run `blocked` with `no sandbox`, when none works. `true` runs them unsandboxed (the gate keeps the scrubbed environment); see [Checks and permissions](team.md#checks-and-permissions). |
| `eng_sandbox_domains` | `[]` | Owner only. Extra hosts (an optional leading `*.`) the engineer's sandbox may reach, on top of the git host and the npm, PyPI, Go and crates registries. A host outside the list is refused, not asked about. |
| `eng_sandbox_allow_read` | `[]` | Owner only. Paths (`~/...` or absolute) the engineer's sandbox may read again, on top of `~/.config/git`. `~/.config`, `~/.config/gh` and anything under `gh` are refused: they hold your own GitHub login. A path under a hidden directory stays hidden unless named exactly. |
| `eng_app_id_command`, `eng_app_key_command` | `cat` of `app-id` and `private-key.pem` under `$HOME/.config/do-no-work/engineer-app/` | Owner only. Commands, run with `bash -c` by the dispatcher (never inside a sandbox, 30 seconds each, no terminal, standard input closed), that print the engineer GitHub App's ID and private key. Keep the key in a path the engineer's sandbox hides (`~/.config`, `~/.ssh`, ...). The dispatcher turns them into a one-hour token for the run's one repo; without a working App the run is `blocked`. See [Engineer token](team.md#engineer-token) |
| `memory_index`, `daily_log` | empty | Files the chief hook reads and the librarian appends to; `~/` is expanded |
| `chief_answers` | `true` | The chief of staff answers engineer questions first and escalates only what it cannot or must not settle. `false` restores the old flow: every question goes to you; see [Questions](team.md#day-to-day) |
| `reap_on_exit` | `false` | Run one `team-dispatch` tick as soon as an engineer run exits, so it is finalised in seconds instead of at the next timer tick; not used with `--once`. The example config sets it to `true` |
| `cross_host_claims` | `false` | Let two or more hosts share one GitHub account without taking the same issue: claim by hidden comment, lowest comment id among live claims wins ([how](team.md#run-two-hosts-at-once)). Off adds no GitHub call and no state file. Set it on every host |
| `claim_stale_minutes` | `45` | Minutes a claim may go unrenewed (by GitHub's timestamps) before another host may take over. Keep it well above `dispatch_every_minutes`; used only when `cross_host_claims` is true |
| `chief_answer_seconds` | `300` | Wall-clock cap for one chief answer pass, separate from `max_run_minutes`; a pass that runs over is killed and the question is escalated |
| `librarian_timeout_seconds` | `1800` | Wall-clock cap (1 to 86400) for the librarian agent run; a run that goes over is killed and the night fails, leaving the watermark for the next run |
| `roles` | `{}` | Extra engineer roles chosen by an `role:<name>` issue label: `{agent, label, allowed_tools?, mcp_servers?, proof?}` per role; `eng` is implicit. See [Engineer roles](team.md#engineer-roles) |
| `reindex_command` | empty | Run by the librarian after a push, with `bash -c` |
| `knowledge` | all empty | The chief's notes: `read_paths`, `write_paths`, `staging_file`, `search_mcp`, `after_write`; see below and [Knowledge](team.md#knowledge) |
| `stale_after_days` | `90` | Lessons older than this since `last_verified` are flagged `stale: true` |
| `eng_git_identity` | `null` (the engineer GitHub App's bot) | `{"name": "...", "email": "..."}`, both required when set: the git author and committer of every engineer run, instead of `<app-slug>[bot]`. Setting it skips the bot lookup. Same value checks as `team_identity`. Leave it out of a copied example unless you mean to replace the bot. See [Engineer token](team.md#engineer-token) |
| `team_identity` | `null` | `{"name": "...", "email": "..."}`, both required when set: the git author written into each seeded run clone. Control characters, angle brackets and surrounding whitespace are refused, and the email needs exactly one `@`. Not read by a run yet |

`knowledge` is an object; every key is optional and a partial object reads with the rest empty:

| Key | Meaning |
|---|---|
| `read_paths` | Files and directories where the chief looks things up (listed in its context, searched by the grep fallback). Absolute or `~/`. It does not restrict `Read` |
| `write_paths` | Directories or files the chief may edit; a [guard hook](hooks.md#team-chief-write-guard) denies every other edit. Empty means the chief edits nothing. Never `/` or `~/` alone |
| `staging_file` | A `.md` file where the chief puts facts from untrusted sources (email, web pages, issue and PR comments), each with source and date. Always writable by the chief, whatever `write_paths` says |
| `search_mcp` | Name of an MCP server in `~/.claude.json` that exposes `search(query, top_n)` over HTTP; empty means grep only. See [`team-knowledge`](scripts.md#team-knowledge) |
| `after_write` | Run with `bash -c` after each chief edit, the edited path as `$1`, for example a reindex then a commit and push script. Failures are shown to the chief. Keep the script outside `write_paths` |

- Unknown keys, wrong types and bad JSON exit 2 with `team: config: <reason>`.
- A missing file exits 2 with a pointer to `examples/team/`.
- `examples/team/` uses `example-owner` placeholders only.

#### `security`

Optional object in `config.json` for [`team-security`](scripts.md#team-security). Unknown keys and wrong types exit 2 with `team: config: security.<key> ...`.

| Key | Default | Meaning |
|---|---|---|
| `report_dir` | `security` | Directory inside the private config repo for `<date>.md` reports of public repos; relative, no `..` |
| `semgrep_rules` | `""` | Absolute or `~/` path to a local semgrep ruleset; empty means semgrep is reported `not configured` |
| `history_commits` | `200` | Commits of history cloned and scanned by gitleaks (1 to 5000) |
| `scan_timeout_seconds` | `300` | Limit for the clone and for each scanner run (1 to 86400) |
| `model_timeout_seconds` | `900` | Limit for the model pass of one repo (1 to 86400) |

#### `miner.json`

Optional, next to `config.json`: settings for [`team-miner`](scripts.md#team-miner). A missing file means the defaults. Unknown keys, wrong types and bad JSON exit 2.

| Key | Default | Meaning |
|---|---|---|
| `window_days` | `7` | Days the miner looks back; `--days` overrides it |
| `projects_dir` | `~/.claude/projects` | Claude Code transcripts to mine; `~/` is expanded; `--projects-dir` overrides it |

Example: [`examples/team/miner.json`](../examples/team/miner.json).

#### `lander.json`

Next to `config.json`: the policy of [`team-lander`](scripts.md#team-lander). It is required for the lander and for the engine's [lander gate](team.md#lander); a missing file stops the lander. Unknown keys, wrong types and bad JSON exit 2.

| Key | Default | Meaning |
|---|---|---|
| `enabled` | required | `false` makes the lander do nothing and cover nothing |
| `owners` | required | Owners searched for the topic |
| `topic` | `claude-team` | GitHub topic that puts a repo in scope |
| `repos` | `[]` | Extra `owner/repo` entries in scope without the topic |
| `review_status_creators` | `[]` | Logins allowed to have created the `independent-review` status; empty turns that evidence off |
| `token_file` | `~/.config/do-no-work/lander/token` | Absolute or `~/` path of the lander's token; mode `600` |

Example: [`examples/team/lander.json`](../examples/team/lander.json).

</details>

### `CLAUDE.md.example`

Global instructions template, copied to `~/CLAUDE.md` if you have none.

| When it runs | Loaded by Claude Code every session |
|---|---|
| **Disable** | Edit or delete `~/CLAUDE.md` |
| **Source** | [`claude/CLAUDE.md.example`](../claude/CLAUDE.md.example) |

<details>
<summary>Details and examples</summary>

- Covers hard rules, worktree rules, code and PR rules (no hacks, comments default to none, fleet PR template, changelog fragments), agent use, autonomy, workflows and UI/UX rules.
- Fill in `<NAME>` and `<ROLE>`.
- The rule "never push to main" is repeated as a deny rule, so it does not depend on the prompt.
- Edit freely. Shrink prose once a rule is enforced by a hook or check.

</details>

### `.worktreeinclude.example`

Copies small gitignored files such as `.env` into new worktrees.

| When it runs | On worktree creation |
|---|---|
| **Disable** | Don't copy it to `.worktreeinclude` |
| **Source** | [`.worktreeinclude.example`](../.worktreeinclude.example) |

<details>
<summary>Details and examples</summary>

- Copy to `.worktreeinclude` so `.env`, `.env.local` and `config/*.local.*` are copied into worktrees Claude Code creates.
- A new worktree then starts with a working `.env`.
- It copies, it does not link. For `node_modules` set `worktree.symlinkDirectories` in settings.

</details>

### `skills-upstream.txt`

Third-party skills installed from their own repos, plus a list of plugins to install yourself.

| When it runs | During `install.sh` and `install.ps1` |
|---|---|
| **Disable** | `DOTFILES_SKIP_UPSTREAM=1` skips all; comment a line out to drop one |
| **Source** | [`skills-upstream.txt`](../skills-upstream.txt) |

<details>
<summary>Details and examples</summary>

- One `owner/repo` per line, installed with `npx skills add -g`.
- A commented section lists plugins to install yourself, including diagram-design: `claude plugin marketplace add cathrynlavery/diagram-design`, then `claude plugin install diagram-design@diagram-design`.
- i-have-adhd (ADHD-friendly output: action first, numbered steps, one next step): `claude plugin marketplace add ayghri/i-have-adhd`, then `claude plugin install i-have-adhd@i-have-adhd`. Installing it changes nothing by itself; `touch ~/.claude/.i-have-adhd-always` turns it on for every session, and saying "stop adhd mode" turns it off for the current one.

</details>

---

## Other files

| File | What |
|---|---|
| [`.pre-commit-config.yaml`](../.pre-commit-config.yaml) | gitleaks, the public-safety check and the `pr-size` and [`comment-check`](scripts.md#comment-checksh) pre-push hooks |
| [`home/`](../home) | `gitconfig` (identity in `~/.gitconfig.local`), `gitignore_global`, oh-my-posh theme, `bashrc.d/dotfiles.sh` (brew, PATH, prompt, `pass`-backed secrets) |
| [`docs/diagrams/`](diagrams) | HTML sources and SVGs for the diagrams, indexed in [diagrams.md](diagrams.md); `.diagram-design` selects the style profile |
| [`docs/workflow-research.md`](workflow-research.md) | What was adopted and what to try next |
| [`examples/team/`](../examples/team) | Software team config, chief instructions and lessons templates, copied to your private `$TEAM_CONFIG_DIR` |
