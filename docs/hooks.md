# Hooks

Hooks are scripts Claude Code runs on events such as a Bash call or a stop. They install to `~/.claude/hooks/`. [Back to the catalogue](REFERENCE.md).

- All matching hooks for a call run. The strictest decision wins: deny, then ask, then allow.
- `permissions.deny` rules in settings beat every hook.
- To disable a hook, delete its entry from `~/.claude/settings.json`. The installer never edits that file.
- Editing hook files or settings from inside a Claude session is blocked on purpose. Use a `!` command or edit by hand.
- Every deny or ask from `autonomy-gate`, `gate-self-merge`, `block-secrets`, `protect-lint-config`, `worktree-guard`, `team-chief-write-guard` and `team-mechanic-write-guard` is logged; see [Decision log](#decision-log).

| Hook | Runs on | Does |
|---|---|---|
| [`autonomy-gate`](#autonomy-gate) | PreToolUse: `Bash` | Guard the dial, the hooks, `main` and git hook bypasses (deny, ask) |
| [`gate-self-merge`](#gate-self-merge) | PreToolUse: `Bash`, `if: Bash(gh pr:*)` | Merge only with `REVIEWED` and green checks (allow, ask) |
| [action guard](#action-guard) | Not a Claude Code hook: every `gh` call, and every `git push` in an enrolled repo, inside a session | Check the merge or push that is really about to run (refuse) |
| [`block-secrets`](#block-secrets) | PreToolUse: `Bash\|Write\|Edit\|MultiEdit\|NotebookEdit\|mcp__.*` | Deny a literal credential in any tool input (deny) |
| [`openspec-autonomy`](#openspec-autonomy) | PreToolUse: `Bash` | Skip prompts for reversible commands in OpenSpec repos (allow, else no opinion) |
| [`protect-lint-config`](#protect-lint-config) | PreToolUse: `Edit\|Write\|MultiEdit` | Ask before lint, format or type-check config changes (ask) |
| [`worktree-guard`](#worktree-guard) | PreToolUse: `Edit\|Write\|MultiEdit\|Bash\|Agent` | Keep work out of primary checkouts; keep worktree agents off stale bases (ask, deny) |
| [`rules-gate`](#rules-gate) | PreToolUse: `Bash\|Edit\|Write\|MultiEdit` | Enforce markdown rule files from `rules.d/`: one file per correction (deny, warn) |
| [`autonomy-toggle`](#autonomy-toggle) | UserPromptSubmit | Flip the dial on "go less" and "go full" |
| [`claude-notify`](#claude-notify) | PermissionRequest, Notification: `idle_prompt` for Notification | Discord DM when a session needs you |
| [`session-context`](#session-context) | SessionStart | Inject last daily-log entry, active todos, HANDOFF |
| [`compact-reinject`](#compact-reinject) | SessionStart: `compact` | Re-inject a rules digest and HANDOFF after compaction |
| [`auto-ff-pull`](#auto-ff-pull) | SessionStart: `startup\|resume\|clear` | Fast-forward a clean checkout that is only behind upstream |
| [`precommit-install`](#precommit-install) | SessionStart: `startup\|resume\|clear` | Install missing pre-commit git hooks in trusted repos |
| [`go-check`](#go-check) | PostToolUse (async): `Write\|Edit\|MultiEdit` | gofmt, vet and lint on the edited package; wakes Claude on failure |
| [`edit-accumulator`](#edit-accumulator) | PostToolUse: `Write\|Edit\|MultiEdit` | Record the files edited this session for `stop-gate` |
| [`stop-gate`](#stop-gate) | Stop; PreToolUse with `--baseline` | Refuse to stop while the repo's fast check fails, or edited files have new type or lint errors (block) |
| [`post-pr-create`](#post-pr-create) | PostToolUse: `Bash`, `if: Bash(gh pr create:*)` | Tell the session how the new PR gets reviewed |
| [`review-handback`](#review-handback) | PreToolUse on `SubagentHandback`, wired in `reviewer.md` | Refuse a malformed reviewer report up to twice, with the line to write |
| [`flip-todo-on-merge`](#flip-todo-on-merge) | PostToolUse: `Bash`, `if: Bash(gh pr merge:*)` | Tick the matching TODO.md line after a merge |
| [`team-chief-context`](#team-chief-context) | SessionStart: `startup\|clear\|compact` | Load the team config, your chief notes and the issue board into a `chief` session |
| [`team-chief-write-guard`](#team-chief-write-guard) | PreToolUse, wired in `chief.md` | Deny a chief file edit outside `knowledge.write_paths` and any Bash command off its short list |
| [`team-mechanic-write-guard`](#team-mechanic-write-guard) | PreToolUse, wired in `mechanic.md` | Confine the mechanic to its worktree, a per-mode write scope and `openspec validate` |
| [`team-chief-after-write`](#team-chief-after-write) | PostToolUse, wired in `chief.md` | Run `knowledge.after_write` after a chief edit |
| [`team-context-budget`](#team-context-budget) | PostToolUse, wired per run by `team-dispatch` | Tell an unattended engineer to hand off at the context budget |

---

Session-start hooks and what they feed into context:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/session-start-dark.svg">
  <img alt="Session start: the SessionStart event fans out to auto-ff-pull, precommit-install, session-context, team-chief-context (chief sessions only) and compact-reinject. Each reports into Claude's context and none of them can block the session." src="diagrams/session-start.svg">
</picture>

---

## Decision log

Each deny or ask appends one JSON line to `${CLAUDE_GUARD_LOG:-~/.claude/guard-log.jsonl}`. Allow and no-opinion exits write nothing.

```json
{"ts":"2026-11-29T03:45:16Z","hook":"autonomy-gate","rule":"push-main","decision":"deny","cmd_sha":"16f880284c51","cwd_repo":"my-repo"}
```

- `cmd_sha` is the first 12 hex of the SHA-256 of what the hook inspected. The text itself is never written, so a secret in it stays out of the log.
  - `autonomy-gate`: the Bash command. `gate-self-merge`: the Bash command after heredoc bodies are stripped.
  - `block-secrets`: the whole hook input, so a secret in file content is hashed with the rest.
  - `protect-lint-config`: the edited file path. `worktree-guard`: the Bash command, or the file path for an edit.
  - `team-chief-write-guard` and `team-mechanic-write-guard`: the whole hook input.
  - When a hook cannot parse its input (`deps-missing`, `parse-failed`), the raw hook input.
- No log is written when neither `HOME` nor an absolute `CLAUDE_GUARD_LOG` is set; the hook warns once on stderr instead.
- `rule` is a short id per exit path (`push-main`, `not-reviewed`, `secret-detected`, `tracked-edit` and so on).
- A failed write prints one `guard-log:` line on stderr and leaves the decision and exit code alone.
- The helpers are [`guard-log.sh`](../claude/hooks/guard-log.sh) and [`guard_log.py`](../claude/hooks/guard_log.py). They install beside the hooks.
- Read it with [`dnw-guard-stats`](scripts.md#dnw-guard-stats), for example `dnw-guard-stats -d 30`.
- The log is never rotated. Delete it by hand when it grows.

---

### `autonomy-gate`

Checks every Bash command and blocks pushes to `main`, git hook bypasses and tampering with the guards.

| When it runs | PreToolUse on every Bash call, no `if` filter |
|---|---|
| **Disable** | Remove the `autonomy-gate.sh` entry under `PreToolUse` > `Bash` |
| **Source** | [`autonomy-gate.sh`](../claude/hooks/autonomy-gate.sh), [`autonomy_gate.py`](../claude/hooks/autonomy_gate.py), [`push-guard.py`](../claude/hooks/push-guard.py) |

<details>
<summary>Details and examples</summary>

**What it blocks**

| Action | Result |
|---|---|
| Write to `~/.claude/autonomy-level` | deny |
| Write to `~/.claude/hooks/` or this repo's `claude/hooks/` | ask |
| `gh api` write to a `statuses/` path (`-f`, `-F`, `-X`, `--input`), only when nothing above denies | ask (rule `status-write`) |
| Push or merge to `main`/`master`, including `git update-ref` | deny at every level |
| A merge by another route than `gh pr merge`: `gh api graphql` naming `mergePullRequest`, `mergeBranch`, `enablePullRequestAutoMerge` or `enqueuePullRequest`, or a mutating `gh api` call to `pulls/<n>/merge`, `merges` or `pulls/<n>/update-branch` (the endpoint is read without scheme in any case, host, `?query`, `#fragment`, percent-encoding, repeated or trailing slashes and `.` or `..` segments; a `$VAR` in the repo or number is read as a placeholder, so `pulls/$N/merge` denies) | deny at every level |
| `gh api` the hook cannot read: an unquoted `$(...)` or backtick (the substitution splits the command, so the rest is never parsed as `gh`), no endpoint, more than one positional word (an unquoted `$VAR` or brace expansion can supply `-X PUT`; redirections such as `2>/dev/null`, `2>&1`, `&>file`, `> file` or a heredoc, and a trailing `# comment`, are not words), or an endpoint holding `*`, `?` or `[` with no `=` (a `?k=v` query string is fine). A merge route in the same command still denies; the ask never replaces a deny | ask |
| `gh api graphql` with a query the hook cannot read: `--input`, a `-f`/`-F` value starting `@`, no `query` field, or any shell expansion in the command (unquoted or double-quoted `$name`, `${`, `$(`, `$'`, a backtick; an unquoted brace, `*`, `?` or `[`; `$` inside single quotes or escaped is a GraphQL variable and is left alone) | ask |
| Git hook bypass: `--no-verify` and its abbreviations, `commit -n`, `core.hooksPath` by any spelling, `SKIP=`/`HUSKY=` before a git command | deny at every level |
| Any push or merge while the dial is `less` | deny |
| Missing `jq` or `python3` | ask |

**How it reads commands**

- `push-guard.py` is the shared parser. It sees through refspecs, `-C`, `-c`, `bash -c`, `eval`, `$(...)`, aliases, quote splitting, line continuations and `gh api`.
- No `if` filter, so `git -C`, `cd && git push` and `VAR=1 git push` are all seen.
- `autonomy-gate.sh` exits without forking when the command text holds no push, merge, commit or hook-bypass keyword, `.claude`, `claude/hooks`, `autonomy-level` or an escape (payloads under 20 KB). Everything else runs one python process, `autonomy_gate.py`, which strips heredocs, scans for tampering and asks `push-guard.py` for the verdict. `git status` takes about 4 ms.
- A heredoc opened inside `$(...)` in double quotes (`git commit -m "$(cat <<'EOF'`) is stripped too, so a commit message that mentions `--no-verify` passes.
- Heredoc bodies that are data (`cat > f <<EOF`, `python3 - <<EOF`) are removed before matching (`push-guard.py --strip`).
- A body on a line that names a shell (`bash <<EOF`, `cat <<EOF | sh`) is still checked.
- The tamper guard inspects write targets (redirects, cp/mv/tee/sed -i operands and similar). Reading or mentioning those paths passes.
- A literal `$HOME/...` target is denied because it cannot be resolved statically.
- If `jq` cannot parse the input, the level file is unreadable or `push-guard.py` fails, it asks instead of passing.

**Examples**

- `echo x > ~/.claude/autonomy-level`: denied.
- `echo x > ~/.claude/hooks/a.sh`: prompts. `cat ~/.claude/hooks/a.sh`: passes.
- Dial at `less`: `git push origin feat` is denied.
- `git push origin HEAD:main` and `git commit --no-verify`: denied at both levels.
- `git commit -m "mention --no-verify"`: passes, also when the message comes from a heredoc in `$(...)`.

**Configure**

- The level lives in `~/.claude/autonomy-level`: `full` or `less`. Missing means `full`.
- The tamper guard applies at both levels.
- Repos that push straight to main by design: one absolute path per line in `~/.claude/hooks/push-main-allow.txt`.

</details>

### `gate-self-merge`

Lets `gh pr merge` through only when the PR has `REVIEWED`, every check is green, and the label came from CI for this head or the head has an independent review.

| When it runs | PreToolUse on Bash, filtered to `gh pr` by the settings `if`; the script itself acts only on `gh pr merge` |
|---|---|
| **Disable** | Remove the entry. Merges go back to the normal prompt |
| **Source** | [`gate-self-merge.sh`](../claude/hooks/gate-self-merge.sh) |

<details>
<summary>Details and examples</summary>

- Reads the PR's labels and the latest run of each check.
- Allows only when `REVIEWED` is present, there is at least one check, and none failed or are pending. Everything else asks.
- A `cancelled` check is ignored only when a later run (higher run id from the details URL) of the same workflow name lists every job `success` or `skipped` and `gh api repos/<repo>/actions/runs/<id>` confirms it is `completed` with conclusion `success`, the same `workflow_id` as the cancelled check's run and `head_sha` equal to the PR head (the rollup omits jobs not yet created, and workflow names are not unique). The API is called only when a cancelled check exists; any failure keeps the check failing. This covers a PR body edit that restarts `claude-review` and cancels the old run, whose job names a renamed matrix job never replaces. A cancelled check with no such run, no workflow name or no run id still asks; `failure`, `timed_out`, `action_required` and pending always ask.
- In every repo, once labels and checks pass, it reads who applied the newest `REVIEWED` label event (`gh api repos/<repo>/issues/<n>/events`). The owner's login cannot be told from a session's `gh`, so the label alone proves nothing unless CI applied it.
  - Every allow needs the merge pinned: the PR is named by a literal number, and the merge segment has exactly one `--match-head-commit <full head sha>` and no `--auto`. The decision is made before the command runs, so an unpinned merge (or one chained after a `git push`) could land a commit nobody reviewed.
  - `github-actions[bot]` (type `Bot`), on a PR without `needs-human`, with the event created at or after the earliest check start on the head, and the merge pinned: allow. The bot's label from before the head moved, and a bot label on a `needs-human` PR, fall to the next rule.
  - Your own login, or the bot as above: the pin, and the newest `independent-review` status on the head is `success`, was created by the user `gh api user` returns (a bot or app never counts), and its description is `independent reviewer PASS on <first 12 of the head> by <reviewer id>`, optionally followed by ` report <16 hex>` (a description with a malformed hash asks). Without those it asks.
  - Any other actor, no `REVIEWED` label event, a newest event that is an unlabel, or a failed or unreadable events call: ask.
  - It reads history, not the labels now on the PR, so removing `needs-human` and adding `REVIEWED` yourself gains nothing.
  - A red check always asks. `-R` is read from the `gh pr merge` segment only. `gh pr -R o/r merge 5` (flags before `merge`) is gated like `gh pr merge`. [`review-pass`](scripts.md#review-pass) posts the status. A PR the owner labels by hand (a fork or Dependabot PR, which `claude-review` skips) asks in a session unless `review-pass` ran: merge it yourself or approve the prompt.
  - It does not prove the CI bot is `claude-review`: any workflow in the repo using `GITHUB_TOKEN` writes the same actor. A PR that rewrites its own review workflow can remove `needs-human` and label itself `REVIEWED` as the bot, and the gate allows that (the pin is still required). That trust is not closed here.
- The script also exits early for other commands. It ignores `gh pr merge` that only appears inside a data heredoc body.
- It does not check the merge method. Squash comes from the review prompt and repo settings.
- No env vars. Needs `gh` and `jq`.

| Command | Result |
|---|---|
| `gh pr merge 12 -R owner/repo --squash --match-head-commit <head>` with `REVIEWED` applied by CI after the head's checks started, and green checks | allow |
| The same without the pin, with another sha, with `--auto`, or after a `git push` in the same command | ask |
| Red check, no label, or no checks at all | ask |
| A second `gh pr merge` in the same command | ask |
| `cd ~/Github/x && gh pr merge 12 --squash --match-head-commit <head>` (no `-R`), reviewed and green | allow; repo read from `x`'s GitHub `origin` |
| Two `cd`s or a `pushd` before the merge without `-R`, or a directory with no GitHub `origin` | ask |
| A shell variable instead of a literal PR number | ask |

</details>

### Action guard

A `gh` wrapper and a git `pre-push` hook that check the action itself, after the shell has finished with the command. The text guards above stay the first line; this is the second.

| When it runs | `guard/gh`: every `gh` call, once the installer's `PATH` line puts it ahead of the real `gh`. `guard/pre-push`: every `git push` in a repo enrolled with `./install.sh --guard-repos DIR`. Both act only when `CLAUDECODE` is set, which Claude Code does in its shells; your own terminal runs the real `gh` and only the hook the repo already had |
|---|---|
| **Disable** | `./install.sh --remove-action-guard` (and `--unguard-repos DIR` to take the shims out of repos) |
| **Source** | [`guard/gh`](../guard/gh), [`guard/pre-push`](../guard/pre-push); installs to `~/.local/share/do-no-work/guard/` |

<details>
<summary>Details and examples</summary>

**`gh` wrapper**

- It receives the final argument list, so `sh -c`, `xargs`, `env`, `command`, a variable and a pipe into a shell all arrive as the same `gh pr merge`.
- It does not imitate gh's parser. It reads the command from the first two arguments and accepts a merge in one written form only: `gh pr merge <number> -R <owner/repo> --squash --delete-branch --match-head-commit <head sha>`. `-R`/`--repo` and `--delete-branch` are optional, `--merge` or `--rebase` may replace `--squash`, and the order after `merge` is free. Every other spelling is refused with that form in the message: a flag or empty argument before the command or between `pr` and its subcommand, `--admin`, `--auto`, `--help`, `--flag=value`, clustered short flags, `--`, a second pull request, a URL or branch name instead of the number.
- An accepted merge runs only when `--match-head-commit` is given once and equals the live head, the PR has `REVIEWED` and at least one check, no check is still running, every failed check has a newer successful run of the same workflow and name (a later skipped or neutral run does not count), and the dial is not `less`.
- Commands on its list of pairs that cannot merge (`gh pr view`, `gh issue list`, `gh run view` and the others this repo's scripts use) are handed to the real `gh` with `exec`: same arguments, stdin, stdout, stderr, terminal, signals and exit code. The cost is one bash start per call, a few milliseconds (`tests/action_guard_gh_test.sh` prints the median of 25 runs for the machine it runs on).
- Any other command first costs one `gh alias list`. It passes unless a gh alias named by its first word, or nested under it, could be something other than a listed pair: an alias with a `$` placeholder, a shell alias (`!...`), an alias of an alias or an alias for an unlisted command is refused, and the message says to run the command it stands for. Extensions and built-in commands outside the list pass.
- One red check is tolerated: a failed `claude-review / review` whose annotations only route the PR to `needs-human`, on a head with a successful `independent-review` status from a user. The annotation rule is the one [`land`](skills.md#land) uses, and a test fails if the two copies differ. Unlike `land`, the wrapper cannot see a verdict file, so run `review-pass` before the merge `land` prints.
- `gh api` reads (no method, field or input flag) pass. A `gh api` call that writes passes only as `gh api [-X <method>] <endpoint> [-f|-F <key=value>]... [--input <file>] [-H <header>] [-q <filter>] [--paginate]`: whole flags from that list (also `--method`, `--raw-field`, `--field`, `--header`, `--jq`, `-i`, `--include`, `--silent`), each value as its own argument, and one endpoint of plain path segments (letters, digits, `.`, `_`, `-`; no query string, host, percent-encoding, placeholder or dot segment). The merge routes `pulls/<n>/merge` and a repository's `merges` are refused with the `gh pr merge` command to use. Field values and bodies are not read, and stdin goes to `gh` untouched. Any `gh api` call with an argument naming a method-override header (`X-HTTP-Method...`) is refused, read or write.
- `gh api graphql` passes only with its document given once as `-f query=...`, and only when the document is a query: it starts with `query` or `{` and holds neither `mutation` nor `subscription`. A document in a file, on stdin or in a `-F` field is refused, and so is every mutation.
- It does not check who applied `REVIEWED`; `gate-self-merge` does.
- Needs `jq` for a merge; without it the merge is refused.

**`pre-push` hook**

- git gives the hook the refs it is about to update and the URL it is pushing to, so a refspec, an upstream setting or a configured push target cannot hide the destination. The destination is read from the end of each line, whatever the source looks like, and a line the hook cannot read is refused.
- Refuses an update or delete of `refs/heads/main` or `refs/heads/master` on any remote, and every push when the dial is `less`. Other branches pass, force pushes included.
- `~/.claude/hooks/direct-main-repos` lists remote URLs, one per line, that may take a fast-forward of `main` directly (a notes repo, say). The URL is compared without its scheme, user and trailing `.git`; a delete or a rewrite is refused there too. The file is yours and is not installed.
- The hook a repo already had is moved to `pre-push.dnw-chained` and still runs after the guard, with the same arguments and input. `pre-commit install` later moves the shim to `pre-push.legacy` and keeps running it; a `pre-push` that pre-commit wrote stays where it is and the shim goes in as its `pre-push.legacy`. A repo whose hooks come from `core.hooksPath` (a directory in the work tree, or a global one) is skipped with a message and is not covered.

**Limits**

- Both parts trust their environment: they run only where the session's own lookup of `gh` and git's own hook run lead to them, and only while the process can tell it is in a session. An agent that sets out to go around either one is not stopped here; the text guards catch the plain spellings of that.
- The hook covers enrolled repos only (run `--guard-repos` again after cloning), and the wrapper checks merges only: any other write to a branch through the GitHub API, with `gh api` or without `gh`, is not checked.
- Only a GitHub ruleset or branch protection on the default branch closes these, because the server enforces it.

Tests: `tests/action_guard_gh_test.sh`, `tests/action_guard_push_test.sh`, `tests/action_guard_install_test.sh`.

</details>

### `block-secrets`

Denies a tool call whose input holds a literal credential.

| When it runs | PreToolUse on `Bash`, `Write`, `Edit`, `MultiEdit`, `NotebookEdit` and MCP tools, `onFailure: block` |
|---|---|
| **Disable** | Remove its PreToolUse entry |
| **Source** | [`block-secrets.sh`](../claude/hooks/block-secrets.sh) |

<details>
<summary>Details and examples</summary>

- Scans every string in `tool_input` for AWS, GitHub, Anthropic, OpenAI, Slack, Stripe and Google keys, private key blocks, `Authorization` bearer tokens and JWTs.
- Placeholders pass: a run of `x`, `...`, `EXAMPLE`, `placeholder`, `your_`, `<name>`.
- One combined `grep -qE` decides the common case (about 14 ms); the per-pattern loop runs only on a hit.
- The reason names the kind of secret, never the value.
- Fails closed: missing `jq`, unparseable input or an unexpected error denies.
- Fix a denial by reading the secret from a password manager or an env var instead of writing it into the call.

</details>

### `openspec-autonomy`

Skips the prompt for reversible commands inside OpenSpec repos.

| When it runs | PreToolUse on every Bash call; acts only when the dial is `full` |
|---|---|
| **Disable** | Remove the entry |
| **Source** | [`openspec-autonomy.sh`](../claude/hooks/openspec-autonomy.sh) |

<details>
<summary>Details and examples</summary>

Acts only in a repo that contains `openspec/config.yaml`. It allows a command with no prompt when every segment starts with an allowlisted verb:

| Tool | Allowed |
|---|---|
| git | `add`, `commit`, `rebase`, `fetch`, `pull`, `switch`, `checkout`, `branch`, `worktree`, `status`, `log`, `diff`, `show`, `stash`, `push` |
| gh | `pr create`, `pr view`, `pr edit`, `pr checks`, `pr list`, `pr comment`, `pr diff` |
| other | `openspec`, `npm test`/`ci`/`run test\|lint\|build\|typecheck`, `pytest`, `uv run pytest\|ruff`, `go test`/`vet`/`build`, `make test\|lint` |

Falls through to the normal prompt (no opinion) on:

- a pipe, `$(`, backtick or redirect
- `rm`, `sudo`, `ssh`, `git reset --hard`, `git clean`
- push to main or force push
- `gh api`, `gh release`, `npm publish`
- anything that touches settings or hooks
- a `cd` or `git -C` into a non-OpenSpec directory (other than `/tmp`)

Example: `git add -A && git commit -m "x"` in an OpenSpec repo is allowed.

**Configure:** reads `~/.claude/autonomy-level`. Edit the `allow` and `hard` regexes in the script to change the lists.

**Warning:** a cloned repo can add `openspec/config.yaml`. Only wire this hook if you keep the `permissions.deny` block from the settings example.

</details>

### `protect-lint-config`

Asks before an edit touches lint, format or type-check config, because agents disable rules to pass.

| When it runs | PreToolUse on `Edit\|Write\|MultiEdit` |
|---|---|
| **Disable** | Remove the `Edit\|Write\|MultiEdit` entry |
| **Source** | [`protect-lint-config.sh`](../claude/hooks/protect-lint-config.sh) |

<details>
<summary>Details and examples</summary>

- Plain config files always ask: `.eslintrc.json`, `eslint.config.*`, `.golangci.*`, `ruff.toml`, `.ruff.toml`, `.prettierrc*`, `biome.json`, `.markdownlint*`, `.pre-commit-config.yaml`, any `*baseline*.json`.
- `pyproject.toml` asks only when the change touches `[tool.ruff|mypy|pyright`.
- `tsconfig*.json` asks only when the change mentions a strictness key.
- Adding `"noImplicitAny": false` to `tsconfig.json` asks with "lint/type config change: fix the code instead, or confirm".
- Editing `src/app.ts` does not ask.
- No env vars. Add file names to `is_plain_config` to extend it.

</details>

### `worktree-guard`

Keeps implementation in worktrees. Asks before an edit or a history-rewriting git command lands in a primary checkout, and denies worktree agents cut from a stale primary.

| When it runs | PreToolUse on `Edit\|Write\|MultiEdit\|Bash\|Agent` |
|---|---|
| **Disable** | Remove its PreToolUse entry |
| **Source** | [`worktree-guard.sh`](../claude/hooks/worktree-guard.sh) |

<details>
<summary>Details and examples</summary>

A primary checkout is one where `--git-dir` equals `--git-common-dir`, under `~/Github`, and not listed in `push-main-allow.txt` beside the hook (the file `push-guard.py` reads for repos that go straight to `main`). Linked worktrees, including agent worktrees, never trigger it. Paths outside `~/Github` exit before any git call.

| Action | Result |
|---|---|
| Edit, Write or MultiEdit of a tracked file in a primary checkout | ask, with the `git worktree add` command |
| New untracked file, missing file, file outside a repo | no opinion |
| Bash `git stash`, `checkout`, `switch`, `reset`, `restore` or `commit` in a primary checkout with tracked changes | ask |
| `git status`, `log`, `diff`, `fetch`, `show`, `stash list`, `worktree ...`, or any git in a clean checkout | no opinion |
| Agent with `isolation: "worktree"` while the primary checkout is off the default branch | deny: `git -C <repo> fetch && git -C <repo> switch <default>` |
| The same agent while the primary checkout is behind `origin/<default>` after an 8 second fetch | deny: `git -C <repo> pull --ff-only` |
| Fetch fails (offline), no default branch found | no opinion |

- Example: an agent runs `git stash` in a primary checkout where you have uncommitted edits. You get the prompt instead of losing the work.
- The Bash match reads the command after heredoc bodies are stripped, so a commit message that says `git commit` does not fire it. `cd` is not followed; `git -C <dir>` is.
- No `onFailure: block`: a crash lets the call through. Without `jq` it does nothing.
- The default branch is `origin/HEAD`, else `origin/main`, else `origin/master`. The fetch is killed after 8 seconds and counts as failed.

</details>

### `rules-gate`

Turns a correction into an enforced rule with one markdown file. It reads `~/.claude/rules.d/*.md` and matches each rule against the Bash command or the new content of an edit.

| When it runs | PreToolUse on `Bash\|Edit\|Write\|MultiEdit` |
|---|---|
| **Disable** | Remove its PreToolUse entry, or delete or set `enabled: false` in one rule file |
| **Source** | [`rules-gate.sh`](../claude/hooks/rules-gate.sh), [`rules_gate.py`](../claude/hooks/rules_gate.py), rules in [`claude/rules.d/`](../claude/rules.d) |

<details>
<summary>Details and examples</summary>

The format follows the official Anthropic hookify plugin, so rule files stay portable; the loading limits follow ECC's hookify runtime.

```
---
name: block-pass-noninteractive
event: bash
pattern: (?:^|[;&|(\n]|\$\()\s*(?:(?:sudo|env|time|nohup|exec|command|then|do|timeout\s+\S+)\s+|[A-Za-z_]\w*=\S*\s+)*pass\s+(?:personal/|show\b|insert\b|generate\b|edit\b|-c\b)
action: block
message: pass hangs on pinentry in a non-interactive shell and a pipeline then feeds an empty value downstream. Ask the user to run it via the `!` prefix.
---
```

| Field | Meaning |
|---|---|
| `name`, `event`, `pattern` | Required. `event` is `bash` or `file`. `pattern` is a Python regex, written bare, 512 characters at most |
| `action` | `warn` (default) or `block` |
| `path` | `file` events only: glob matched against the full path or the basename |
| `message` | Shown to Claude. Defaults to the body after the frontmatter, then the name |
| `enabled` | `false` skips the rule |

| Match | Result |
|---|---|
| `block` rule | deny with the message |
| `warn` rule | message as `additionalContext` and `systemMessage`; no permission decision, so other prompts still apply |
| Several rules | any `block` wins; every message of the winning kind is listed, in filename order |
| No match, no `rules.d/`, or a tool that is not Bash/Edit/Write/MultiEdit | no opinion |

- Bash rules see the command text; file rules see `content` and `new_string` (every edit of a MultiEdit).
- A rule is skipped with one `rules-gate: skipped <file>: <reason>` line on stderr and in `systemMessage` when its frontmatter is missing or malformed, a field is missing, a value is a YAML block scalar (`|` or `>`; write the message on one line), the regex does not compile or is too large or deeply nested, the pattern is over 512 characters, the file is over 64 KiB or not a regular file, or the event is `prompt` or `stop` (not supported yet). A leading BOM and CRLF line endings are accepted. The other rules still run, and the hook never exits non-zero.
- A regex that takes longer than 25 ms is abandoned, reported once, and does not block. On a platform without `setitimer` (native Windows Python) the per-regex timeout is unavailable; the hook says so and still runs every rule under the total budget. The whole run has a 0.5 second budget and 100 rules at most. Input over 256 KiB is reported and matched as its first and last 128 KiB, so padding cannot hide a match.
- Malformed payloads (a `tool_input` or command that is not the expected type, bad `edits` entries) are skipped with a message, never a crash.
- Rule prefixes match a command at the start of any line or after `;`, `&`, `|`, `(`, a backtick or `$(`, and past `sudo`, `env`, `time`, `timeout N`, `nohup`, `exec`, `command`, `then`, `do` and `VAR=x`. `warn-git-stash` fires on every stash form except `list`, `show` and `branch`.
- No `onFailure: block`: a crash lets the call through. Without `python3` it does nothing and says so.
- Speed: about 45 ms per call with three rules, mostly Python start-up.
- Seed rules: `block-pass-noninteractive` (pass hangs without a TTY), `warn-git-stash` (use a WIP commit), `warn-gnu-sed-in-place` (`sed -i` without a suffix breaks on macOS).
- Add a rule with the [`hookify`](skills.md#hookify) skill. Personal rules go in the overlay at `claude/rules.d/`; they install beside the repo's.

</details>

### `autonomy-toggle`

Flips the autonomy dial when your whole prompt is "go less" or "go full".

| When it runs | UserPromptSubmit |
|---|---|
| **Disable** | Remove the `UserPromptSubmit` entry. The file can still be edited by hand |
| **Source** | [`autonomy-toggle.sh`](../claude/hooks/autonomy-toggle.sh) |

<details>
<summary>Details and examples</summary>

- Writes `less` or `full` to `~/.claude/autonomy-level`.
- Also accepts "go into less", "go into less mode" and the same for full. Case-insensitive; a trailing `.` or `!` is ignored.
- `go less` blocks push and merge until you type `go full`.
- "go less strict on X" does nothing.
- Install writes `full` if the state file is missing.

</details>

### `claude-notify`

Sends you a Discord DM when a session needs approval or has gone idle.

| When it runs | PermissionRequest, and Notification with matcher `idle_prompt` |
|---|---|
| **Disable** | Remove both entries |
| **Source** | [`claude-notify.sh`](../claude/hooks/claude-notify.sh) |

<details>
<summary>Details and examples</summary>

- Sends through a Discord bot: the tool and a redacted command, or an idle notice.
- Secret-like strings in the message are redacted.
- Prints nothing on stdout, so it never decides a permission.
- One DM per session per 120 s.
- Format: Discord markdown. Approval is `### 🔐 Approval needed · <worktree dir>`, then `-# WSL · <session tag> · Bash`, then the command in a code block (backticks replaced so it cannot break out). Idle is `### ⏳ Waiting for you · <dir>`; other types use `### 🔔 <type> · <dir>`.
- `claude-notify.sh --message "<text>"` sends one DM synchronously. `dnw-apply` uses it. Exit 1 if it could not be sent.
- Needs `python3` and `curl`.

| Env | Meaning |
|---|---|
| `CLAUDE_NOTIFY_ENV` | Env file path, default `~/.config/claude-notify/env`. It must set `DISCORD_BOT_TOKEN` and `DISCORD_OWNER_ID`; without it the hook logs and does nothing |
| `CLAUDE_NOTIFY_STATE` | State and log dir |
| `CLAUDE_NOTIFY_DEDUPE_SECS` | Dedupe window |
| `CLAUDE_NOTIFY_SYNC` | Send in the foreground |

</details>

### `session-context`

Loads your last daily-log entry, active todos and the repo's handoff note at session start.

| When it runs | SessionStart, every start |
|---|---|
| **Disable** | Remove the entry |
| **Source** | [`session-context.sh`](../claude/hooks/session-context.sh) |

<details>
<summary>Details and examples</summary>

- From `~/Github/personal-kb/`: the most recent daily-log day, the "in progress" todo section and the "current work" notes.
- From the repo: `.claude/HANDOFF.md` and live git state. Marked STALE when the handoff commit differs from HEAD.
- Falls back to a "read the files" instruction if slicing finds nothing.
- Skips the KB part if the folder is missing. Only the HANDOFF part then applies.
- Lines are clipped at 180 characters.
- The KB path is hard-coded. Edit `KB` in the script.
- Prints nothing when `DNW_TEAM_ROLE` is set to anything but `chief`, so unattended engineer runs get no routine and no daily-log content.
- Effect: a new session opens with context in place, so Claude asks about meetings and goals instead of reading three files.

</details>

### `compact-reinject`

Puts the rules digest and handoff note back into context after compaction.

| When it runs | SessionStart with matcher `compact` |
|---|---|
| **Disable** | Remove the `compact` entry |
| **Source** | [`compact-reinject.sh`](../claude/hooks/compact-reinject.sh) |

<details>
<summary>Details and examples</summary>

- Prints `~/.claude/compact-digest.md` and the first 30 lines of the repo's `.claude/HANDOFF.md`.
- Always exits 0. Missing files are skipped.
- After `/compact`, the digest of hard rules reappears in context.
- `COMPACT_DIGEST` overrides the digest path. Write the digest yourself.

</details>

### `auto-ff-pull`

Fast-forwards the session's checkout when it is clean and only behind upstream.

| When it runs | SessionStart: `startup`, `resume`, `clear` |
|---|---|
| **Disable** | Remove the entry |
| **Source** | [`auto-ff-pull.sh`](../claude/hooks/auto-ff-pull.sh) |

<details>
<summary>Details and examples</summary>

- Fetches with an 8 s timeout, then runs `git pull --ff-only` only when the branch is behind and the tree is clean.
- Dirty, diverged, fetch-failed and pull-failed checkouts are left alone and reported in the session context.
- Silent when up to date, when there is no upstream and outside a repo.

</details>

### `precommit-install`

Installs the repo's pre-commit git hooks at session start when they are missing.

| When it runs | SessionStart: `startup`, `resume`, `clear` |
|---|---|
| **Disable** | Remove the entry |
| **Source** | [`precommit-install.sh`](../claude/hooks/precommit-install.sh) |

<details>
<summary>Details and examples</summary>

- Acts only when `.pre-commit-config.yaml` exists, `origin` is owned by a user or org in `CLAUDE_STOP_GATE_OWNERS`, and a hook type from `default_install_hook_types` (default `pre-commit`) is missing from `$(git rev-parse --git-common-dir)/hooks`.
- Runs `pre-commit install --install-hooks --hook-type <each type>` with a timeout and reports the result in the session context. Reports it when `pre-commit` is not on PATH.
- Silent and cheap when nothing is missing, the repo is untrusted or there is no config.
- A worktree installs into the shared hooks directory, so the primary checkout gets them too.

| Env | Meaning |
|---|---|
| `CLAUDE_PRECOMMIT_INSTALL_TIMEOUT` | Seconds, default 60 |
| `CLAUDE_STOP_GATE_OWNERS` | Space-separated GitHub users or orgs |

</details>

### `go-check`

Runs gofmt, `go vet` and golangci-lint on the edited Go package in the background.

| When it runs | PostToolUse on `Write\|Edit\|MultiEdit`, async; exits at once for non-Go files |
|---|---|
| **Disable** | Remove the entry |
| **Source** | [`go-check.sh`](../claude/hooks/go-check.sh) |

<details>
<summary>Details and examples</summary>

- Finds the file's `go.mod`, then runs `gofmt -l` on the file and `go vet` on its package.
- Runs `golangci-lint run --new-from-rev=HEAD` if installed. 90 s lint timeout, 40-line clipping.
- Does not run `go test`. `stop-gate` does.
- Wired `async` with `asyncRewake`. Success is silent. A failure prints the report to stderr and exits 2, which wakes Claude with it as a system reminder.
- Editing `internal/store/db.go` checks `./internal/store` only. A vet error arrives a moment later without blocking the edit.
- No env vars. Needs `go` and `gofmt` on PATH (`/usr/local/go/bin` and `~/go/bin` are appended).

</details>

### `edit-accumulator`

Records the absolute path of every file Claude writes or edits, so `stop-gate` can check just those files.

| When it runs | PostToolUse on `Write\|Edit\|MultiEdit`, synchronous |
|---|---|
| **Disable** | Remove the entry (`stop-gate` then skips the edited-file check) |
| **Source** | [`edit-accumulator.sh`](../claude/hooks/edit-accumulator.sh) |

<details>
<summary>Details and examples</summary>

- Appends `tool_input.file_path` (made absolute against `cwd`) to `claude-edited-<session_id>` in `$XDG_RUNTIME_DIR`, or in `${TMPDIR:-/tmp}/claude-<uid>` (created mode 700) when that is unset, once per path. Prints nothing and always exits 0.
- A symlinked accumulator file, or a directory that is a symlink or not yours, is ignored: nothing is written or truncated through it.
- `stop-gate` drops the entries under the repo it just checked after a clean stop (or a clean tree) and keeps entries for other repos edited in the same session.
- Never formats or writes to the edited files.

</details>

### `stop-gate`

Refuses to let Claude stop while the repo's fast check fails or the files edited this session have new type or lint errors.

| When it runs | Stop |
|---|---|
| **Disable** | Remove the `Stop` entry |
| **Source** | [`stop-gate.sh`](../claude/hooks/stop-gate.sh) |

<details>
<summary>Details and examples</summary>

If the working tree has changes, it runs the check and blocks the stop with the failure output (40 lines).

**Which check** (first match wins)

1. `$CLAUDE_STOP_GATE_CMD`
2. The first line of `.claude/stop-gate`
3. Auto-detect: `go vet ./... && go test ./...`, `npm test --silent`, `uv run --frozen pytest -q -x` (uv.lock repos) or `python3 -m pytest -q -x`, plus `openspec validate --strict --all` when `openspec/config.yaml` exists

**Lets the stop through when**

- the same failure repeats under `stop_hook_active` (with a message)
- not in git, the tree is clean, or no check is found
- the working tree (HEAD, `git diff HEAD`, untracked files and their checksums) matches the last passing run in the session, so question-only turns skip the check

A failing run is never remembered.

**Edited-file check** (trusted repos only; needs `edit-accumulator` wired). After the check above passes, or when there is none, `stop-gate` runs `stop-typecheck.sh` on the files recorded this session:

- `tsc --noEmit -p .` once per distinct nearest `tsconfig.json`, using the nearest `node_modules/.bin/tsc`.
- `ruff check --no-cache` on edited `.py` files whose nearest `pyproject.toml` has `[tool.ruff`, `ruff.toml` or `.ruff.toml`.
- Only findings in edited files that are new against `HEAD` block. The same check is run on a `git archive` of `HEAD` and findings are compared without line and column numbers, so an old error that moved does not block. With no `HEAD`, every finding counts.
- A missing `tsc` or `ruff` skips that check with one stderr note. It is neither a failure nor silent.
- A `tsc` that crashes (exit above 2, or non-zero with no `error TS` line) is reported in the stop's `systemMessage` and does not block, so a broken tool cannot trap the session. A crashed `HEAD` run counts as an empty baseline, so current findings still block.
- `tsc` runs with `--incremental --tsBuildInfoFile` pointing into a temp dir, so a repo with `incremental` or `composite` gets no `.tsbuildinfo` written into it. The check never writes to your files.
- The check has its own timeout, `CLAUDE_STOP_TYPECHECK_TIMEOUT` (default 90 s), on top of `CLAUDE_STOP_GATE_TIMEOUT` (300 s). Both limits use a perl watchdog (present on macOS and Linux; falls back to `timeout`/`gtimeout`) that kills the whole process group on timeout. The Stop hook's own `timeout` in `settings.json` must be at least the sum of the limits that can run (390 s for the defaults). The example config ships 240 s, so until you raise `timeout` on the Stop hook in your `settings.json`, Claude Code ends the hook at 240 s and the 300 s default is never reached.
- Findings are compared as a set of `file` + message. If `HEAD` already has an error with the same message in the same file, a second identical new error in that file does not block (known limit).
- Loop breaker, intended: a failing edited-file check blocks once. If Claude stops again under `stop_hook_active` with the identical output, the stop is allowed with a message; a different failure blocks again.

Example block, after editing `src/a.ts`:

```
stop-gate: type/lint check of edited files failed (exit 1). Fix before finishing.
tsc --noEmit -p .: new errors
src/a.ts(3,5): error TS2322: Type 'string' is not assignable to type 'number'.
```

**Session scope.** Wire `stop-gate.sh --baseline` under PreToolUse. On the session's first tool call in a repo (the repo of the edited file, else the cwd) it records the tree fingerprint. At stop, a tree identical to that baseline is skipped: uncommitted edits that were already there, with the session changing nothing, do not run the check. Without a baseline the check runs as before. Edits you make to the tree mid-session count as the session's.

Example: Claude edits a Go file and tries to finish with a failing test. The stop is blocked with the `go test` output.

| Env | Meaning |
|---|---|
| `CLAUDE_STOP_GATE_CMD` | Check command; runs in any repo |
| `CLAUDE_STOP_GATE_TIMEOUT` | Seconds, default 300 |
| `CLAUDE_STOP_TYPECHECK_TIMEOUT` | Seconds for the edited-file check, default 90 |
| `CLAUDE_STOP_GATE_OWNERS` | Space-separated GitHub users or orgs |

Repo-defined checks (`.claude/stop-gate`, auto-detect) run only when `origin` is owned by one of those owners, so a cloned repo cannot run code. Keep the check fast.

</details>

### `review-handback`

Refuses a malformed `reviewer` report before its caller sees it.

| When it runs | PreToolUse on `SubagentHandback`, declared in the `hooks:` frontmatter of [`claude/agents/reviewer.md`](../claude/agents/reviewer.md), so no settings entry; it fires for the installed user-level card (a project card in an untrusted folder did not fire it) |
|---|---|
| **Disable** | Remove the `hooks:` block from the card |
| **Source** | [`review-handback.sh`](../claude/hooks/review-handback.sh) |

<details>
<summary>Details and examples</summary>

- Acts only on `agent_type` `reviewer`. The check is `review-save --check-report`: the last line is `VERDICT: PASS` or `VERDICT: BLOCK`, the two lines before it are `Reviewed head: <40 hex>` and `Review scope: full|delta since <40 hex>` (only when the reviewer's prompt holds a 40-character sha, or cannot be read), a delta has `Reviewer model: <id>` before the scope line, and every `Prior:` line is `Prior: <id> fixed|open|disputed`.
- Refuses with exit 2 and the line to write on stderr. The third hand-back of one run goes through (the count is in `$XDG_RUNTIME_DIR` or `$TMPDIR`, under `dnw-review-handback-<uid>/<agent-id>`).
- Any failure of its own (bad input, no `review-save`, an unwritable state directory) lets the report through; `review-save` is the strict step.

</details>

### `post-pr-create`

Tells the session how its new PR gets reviewed and merged.

| When it runs | PostToolUse on Bash, filtered by the settings `if` to `gh pr create`; speaks only when the command runs `gh pr create` and stdout has a bare PR URL line |
|---|---|
| **Disable** | Remove its PostToolUse entry |
| **Source** | [`post-pr-create.sh`](../claude/hooks/post-pr-create.sh) |

<details>
<summary>Details and examples</summary>

The repo comes from the PR URL, not the hook cwd. Local workflows are used when the cwd is that repo; otherwise the workflows at the PR head are read with `gh api`. If neither can be read it says the review path is unknown instead of "no CI review".

**Repo has a workflow mentioning `claude-review`:**

- CI reviews and applies `REVIEWED`.
- Wait with `CI_WAIT_TIMEOUT=270 ci-wait <N> -R <owner/repo>` in the foreground (Bash timeout 300000), and call it again on `timed out`.
- Merge with `gh pr merge <N> --squash --delete-branch --match-head-commit <head>` (the full sha from `gh pr view <N> --json headRefOid -q .headRefOid`) only when labelled and green. `gate-self-merge` asks for an unpinned merge.
- Never add `REVIEWED` itself to a PR without the `needs-human` label. A review block is a red check to fix. A `needs-human` PR takes the independent-review path below.

**Otherwise:**

- Spawn one independent reviewer agent on the final head.
- On `VERDICT: PASS` with every check green, save the verdict to a file; it must carry the reviewer's lines `Review scope: full` and `Reviewed head: <head>`. In any repo, run `review-pass <owner/repo> <N> <head> <verdict-file> <reviewer-agent-id>` (the id the Agent tool returned) to post the `independent-review` status the gate needs.
- Then add `REVIEWED` with `gh pr edit <N>` in one call.
- Then merge in a separate call with `gh pr merge <N> --squash --match-head-commit <head>`.
- Never merge red, pending or BLOCKed. A push after the review needs a re-review. Implementation agents never label or merge.

- Silent for every other Bash call, even when the `if` filter lets one through (loops, `ssh '...'`, heredocs that mention `gh pr create`) or a create fails.

- Always exits 0.
- The PR number comes from the `/pull/<N>` URL in the command output when present.
- See the [Claude review workflow](config.md#claude-review).
- It replaces the old inline hook that told the session to label its own PR.

</details>

### `flip-todo-on-merge`

Ticks the matching `TODO.md` line after a PR merges.

| When it runs | PostToolUse on Bash, `if: Bash(gh pr merge:*)` (second entry in the example) |
|---|---|
| **Disable** | Remove the second PostToolUse Bash entry |
| **Source** | [`claude/skills/backlog/flip-todo-on-merge.sh`](../claude/skills/backlog/flip-todo-on-merge.sh) |

<details>
<summary>Details and examples</summary>

- The example pipes the hook JSON to the script, which reads `gh pr merge <N>` and any `-R`/`--repo` from the command.
- With no PR number it flips nothing; it never guesses "the latest merged PR". A `-R` naming another repo than the cwd repo's `origin` also flips nothing.
- After `gh pr merge <N>`, flips an open `- [ ]` line in the repo's `TODO.md` to `- [x]` when a change ID from the PR title or head branch name is the line's leading tag (the first token after the checkbox). A PR with no ID in either flips nothing.
- A leading-ID line followed by `follow-up`, `follow-ups` or `evidence` stays open, and so does a line that only mentions the ID later: those record work the PR did not do.
- Lines the merged PR added to `TODO.md` (read from `gh pr diff <N>`) are left open, so a PR's own follow-ups are not ticked. If the diff cannot be read, nothing is flipped and the reason is logged.
- A merge of PR 154 titled `[fix-12] ...` ticks the open TODO line that starts with `fix-12`.
- Supports `--dry-run`.
- Wiring notes: [`claude/skills/backlog/hook-install.md`](../claude/skills/backlog/hook-install.md).

</details>

### `team-chief-context`

Loads the team's state into a `chief` session at start, `/clear` and compaction. See [Software team](team.md).

| When it runs | SessionStart: `startup\|clear\|compact` |
|---|---|
| **Disable** | Remove the entry from `~/.claude/settings.json` |
| **Source** | [`team-chief-context.sh`](../claude/hooks/team-chief-context.sh) |

<details>
<summary>Details and examples</summary>

- Acts only when the input's `agent_type` is `chief` or `DNW_TEAM_ROLE=chief`; any other session gets no output.
- One `additionalContext` with sections, each clipped (lines to 180 characters): team config summary (with `allow_topic` set: the topic and the repos in scope now), your `chief.md` (first 150 lines), the `memory_index` (80), today's `daily_log` section (60, or "no entry today"), `knowledge`, `lessons`, `open questions` (open `question` issues in allowed repos), the board (open `ready` and `claimed:eng` issues in allowed repos) and `labels`. One line each, 40 at most per section.
- `knowledge` lists the read and write paths, the staging file, whether `after_write` is set and whether the search server answers (one `initialize` call, 2 seconds); it says `not reachable` with the reason, and that grep is used, when it does not, and `not configured` when `knowledge` is unset.
- `lessons` lists `$TEAM_CONFIG_DIR/lessons/*.md` (not `README.md`): current lessons first, newest `last_verified` first, then `[stale]` ones, one line each (`title (repos; verified date): first body line`), at most 30 lines and 5000 bytes with a count of the rest, between fence lines because the librarian writes them from PR text. A missing or empty directory is stated.
- After the board, `labels` makes sure each in-scope repo has the team labels `ready`, `question`, `needs-human`, `claimed:eng` and `epic`: one `gh label list` per repo, then `gh label create` (never `--force`, so an existing label keeps its colour and description) for each missing one, with the colours and descriptions of `team_label_spec` in `bin/team-lib.sh`, which `team-dispatch` also uses. A repo that is complete is stamped in `<state dir>/labels/` and skipped for 24 hours. A failure names the repo and label in the context (`could not ensure label epic in o/app: ...`), leaves the repo unstamped and never stops the session; the chief's Bash guard is unchanged, so the model cannot create labels itself. The labels section also has its own 5 second budget (`TEAM_LABELS_BUDGET`) inside the hook deadline, covers the repo enumeration, runs repos in parallel batches of 10 and shows at most 8 lines. Skipped with a note when the board lookup failed.
- With `allow_topic` set, a `default branch heads` section after the config lists each in-scope repo's default-branch head SHA (`owner/repo  <sha>`, or `unavailable (reason)`; first 40 repos, one parallel `gh api` call each), so the chief reads from GitHub and cites what it read.
- After the board, `verify coverage` lists the allowed repos with no verify skill (and any it could not check) as candidate issues; the hook files nothing, the chief decides. One `gh api` lookup per repo, run in parallel batches.
- One hook-wide deadline (11 seconds from the start, `TEAM_CHIEF_HOOK_DEADLINE` to change it) covers every `gh` call in every section: each call gets the smaller of its own cap and the time left, and a call with less than a second left is refused. The search-server check of `knowledge` is under the same deadline (`search: <name> not checked this run (time budget spent)`). A section that runs out says `time budget spent` (`labels not checked this run in <repo>` for labels) and everything already gathered is still emitted, so the session never loses its context to the 15 second SessionStart timeout.
- The board's searches (one per owner and label) run in parallel, each into its own scratch file, and are joined in owner then label order, so the output is what a serial run gives; the first failure in that order is the one reported. With 2 owners the board span fell from 6.7 s to 1.1 s at 1.1 s a call.
- Each `gh` call, the topic search included, is killed after at most 4 seconds (less near the deadline); both the questions and the board then say `board unavailable`, and `verify coverage` is skipped with a note so a dead `gh` costs one timeout. A failed topic search names the owner and the reason, and no repo of that owner is listed.
- Missing config: one line naming where to copy `examples/team/` from.
- Always exits 0. Sources `~/.local/bin/team-lib.sh`. Test: `tests/team_hooks_test.sh`.

</details>

### `team-chief-write-guard`

Lets the chief use `Edit`, `Write`, `MultiEdit` and `NotebookEdit` only inside your `knowledge.write_paths`, the `staging_file` and its scratch directory, and limits its `Bash` to a short command list. A guard hook: it only denies.

| When it runs | PreToolUse for the four file tools and `Bash`, only while the `chief` agent is active |
|---|---|
| **Disable** | Remove `Edit`, `Write` and the `hooks:` block from `~/.claude/agents/chief.md` (the guard is then moot); do not delete only the script, a missing script blocks every edit |
| **Source** | [`team-chief-write-guard.sh`](../claude/hooks/team-chief-write-guard.sh) |

<details>
<summary>Details and examples</summary>

- Wired in the agent file, not in `settings.json`: a frontmatter hook runs only while that agent is active, including `claude --agent chief` as the main session, and the input carries `agent_type`. The command is `DNW_TEAM_ROLE=chief bash ~/.claude/hooks/team-chief-write-guard.sh || exit 2`, so a missing script or a crash blocks the call. Checked end to end with Claude Code 2.1.336: an edit inside a write path went through, one outside and one through a symlink were denied, and a missing script blocked.
- Fail-open limit: Claude Code lets a call through when a hook times out. The timeout is 30 seconds, the script makes no network call and it refuses oversized input before parsing it, so it ends in under a second (0.9 s measured for the largest input it accepts); a machine too loaded to run it in 30 seconds would let calls through.
- Acts when `agent_type` is `chief` or `DNW_TEAM_ROLE=chief`; any other session, and any other tool (`Bash`, `Read`), gets no output.
- The target is canonicalised first: `..` is applied and every symlink followed, a dangling final one too. It must be absolute (a relative path is denied), and inside a `write_paths` root, be the `staging_file` or sit in the scratch directory `<team state dir>/chief-scratch` (where the chief drafts issue bodies; `after_write` does not run for it). Never allowed, whatever the case of the name: anything under `~/.claude`, `$TEAM_CONFIG_DIR/config.json` (it holds the scope) or a `.git` path.
- `Bash` is allowed only as one plain command with the head `gh`, `git`, `team-status`, `team-knowledge`, `team-security` or `team-mechanic`, parsed by the hook rather than a shell: control characters, `; & | < > ( ) { } * ? [ ] # !`, a backslash, and `$` or a backtick outside single quotes are refused. A command over 2048 bytes or 64 words is denied before it is parsed, and so is a tool call over 1 MiB, so long text goes in `--body-file`.
- `gh` is an allowlist, not a deny list: `issue create|view|comment|edit|list`, `search issues|code`, `pr view|list` and `api`, each with a fixed table of flags, read the way `gh` reads them (`--flag value`, `--flag=value`, `-Fvalue`, grouped short flags). A flag that is not in the table for its subcommand, an abbreviation and `--` are denied. The tables are in the source and in the `fix-142-chief-guard-flags` spec.
- Every `gh` subcommand, read or write, needs exactly one `-R <owner/repo>` (or `--repo`), and that repo must pass the local part of `team_repo_allowed` (matched by `allow_repos`, not in `deny_repos`, not the engine repo, not the private config repo; no network call, so a topic scope is not consulted). `gh api` is a GET of one `repos/<owner>/<repo>/...` endpoint whose repo passes the same check, with `--jq`, `--paginate`, `--slurp` and an `Accept` header (quote an endpoint holding `?`). `view`, `comment` and `edit` take numbers only; `create` and `list` take no argument; searches and lists take no `repo:`, `org:` or `user:` qualifier, `OR` or parentheses.
- Labels on writes are an allowlist: the chief may add `ready`, `needs-human`, `role:design` and `epic` and remove `question` and `needs-human`. A label filter on a read may be any label but `REVIEWED`. `--body-file` may appear once and only for a file in the scratch dir, a write path or the staging file. A `--jq` program holding `env` is refused.
- `git` only for `status`, `log`, `show`, `diff`, `rev-parse`, `ls-files`, `ls-tree`, `describe` and `shortlog` with a fixed table of read flags spelled in full, and no absolute path or `..` segment as an argument. `team-status` takes `--json`, `--all`, `--coverage`; `team-knowledge` takes `status` or `search <query> [k]`; `team-mechanic` takes exactly `build --detach '<text>'` (one single-quoted argument) or `repair --detach` with an optional `--recent` or run key of `[A-Za-z0-9_.-]`, nothing else (no other flag, pipe, `$` or double quotes). An agent's `tools` field cannot scope Bash (`Bash(gh:*)` is not supported there), and permission rules live in `settings.json`, so this hook is the only layer.
- Denies, with a reason, on any failure: unreadable input, no `tool_name` or path, the lib missing, a config that does not load, a path it cannot resolve, an empty `write_paths`. A path inside prints nothing, so your permission mode still decides whether you are asked.
- Not covered: the chief posting text it has read into an issue with `--body`. Keep `after_write` and any script it runs outside `write_paths`.
- Logs each deny with the shared guard log. Tests: `tests/team_chief_flags_test.sh` (the `gh` and `git` tables), `tests/team_chief_guard_test.sh` (every command form the chief card prescribes, each forbidden class and the write tools, all run through this hook) and `tests/team_knowledge_test.sh`.

</details>

### `team-mechanic-write-guard`

Confines the headless `mechanic` (run by `team-mechanic`) to its worktree. A guard hook: it only denies.

| When it runs | PreToolUse for the file tools, `Read`, `Glob`, `Grep` and `Bash`, only while the `mechanic` agent is active |
|---|---|
| **Disable** | Remove the `hooks:` block from `~/.claude/agents/mechanic.md`; the mechanic is then unconfined, so delete the agent instead |
| **Source** | [`team-mechanic-write-guard.sh`](../claude/hooks/team-mechanic-write-guard.sh) |

<details>
<summary>Details and examples</summary>

- Wired in the agent file like the chief's guard, with `DNW_TEAM_ROLE=mechanic` and `|| exit 2`. `team-mechanic` sets `DNW_MECHANIC_ROOT` to the worktree, `DNW_MECHANIC_IO` to the run directory next to it (`<worktree>.io`, passed to `claude` with `--add-dir`) and `DNW_MECHANIC_MODE` to `build` or `repair`; without the root or the run directory, or with another mode, every call is denied.
- `Edit`, `Write`, `MultiEdit` and `NotebookEdit`: the canonical path (`..` applied, symlinks followed) must sit, in build mode, be `claude/agents/<role>.md`, `examples/team/roles/<role>.json`, under `openspec/changes/feat-<role>-role/` or a new file under `tests/` or `docs/` (never an existing file), in repair mode under `bin/`, `claude/agents/`, `docs/`, `openspec/changes/`, `tests/` or `changelog.d/` or be `TODO.md`, and in both be `pr-body.md` or `result.json` in the run directory (repair also `diagnosis.md`). `claude/hooks/`, `.github/`, settings files, `scripts/`, `openspec/specs/` and the private config are outside both.
- `Read`, `Glob` and `Grep` stay inside the root and the run directory; a glob with `..` or an absolute pattern outside is denied.
- `Bash` is one plain command: `openspec validate <id|--all> [--strict]`. The mechanic cannot run tests, because a test it wrote is code; the script runs them in a sandbox. The parser is the chief guard's.
- Denies, with a reason, on any failure. Tests: `tests/team_mechanic_test.sh`.

</details>

### `team-chief-after-write`

Runs your `knowledge.after_write` command (reindex, commit, push) after the chief edits a note.

| When it runs | PostToolUse for the four file tools, only while the `chief` agent is active |
|---|---|
| **Disable** | Leave `after_write` empty, or remove the PostToolUse block from `~/.claude/agents/chief.md` |
| **Source** | [`team-chief-after-write.sh`](../claude/hooks/team-chief-after-write.sh) |

<details>
<summary>Details and examples</summary>

- Runs once per successful edit: `bash -c "$after_write" team-knowledge-after-write <path>`, the canonical edited path as `$1` and stdin closed. Make it idempotent.
- Success: an `additionalContext` line saying it ran. Failure: exit 2 with `after_write failed (exit N)` and the last 10 lines of its output on stderr, which the chief sees and relays to you.
- A path outside the write scope, a config that does not load or a missing lib is reported the same way and runs nothing. Empty `after_write` prints nothing.
- Test: `tests/team_knowledge_test.sh`.

</details>

### `team-context-budget`

Warns an unattended engineer once, when its context reaches `handoff_ratio` of `context_window_tokens`, so it commits, writes a handoff and stops.

| When it runs | PostToolUse, only in runs started by `team-dispatch` (the dispatcher adds it through the run's `--settings` file) |
|---|---|
| **Disable** | Not in your settings. Remove the hook from the settings file `write_settings` generates in [`bin/team-dispatch`](../bin/team-dispatch) |
| **Source** | [`team-context-budget.sh`](../claude/hooks/team-context-budget.sh) |

<details>
<summary>Details and examples</summary>

- Acts only when `DNW_TEAM_ROLE=eng`; otherwise prints nothing.
- Reads the last assistant message's token usage from the transcript. At or over the ratio it prints a PostToolUse `additionalContext` telling the agent to hand off now, once per run (marker `budget-warned` in the run directory named by `DNW_TEAM_IO`; without it the hook says so and prints nothing).
- An unreadable transcript or config prints one stderr line and nothing else. Always exits 0. Sources `~/.local/bin/team-lib.sh`.
- Test: `tests/team_hooks_test.sh`.

</details>
