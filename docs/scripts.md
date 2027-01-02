# Scripts

CLI scripts in `bin/` install to `~/.local/bin/`. Most are bash; `engraph-mcp-proxy` and `token-ledger` are Python. Repo scripts in `scripts/` and the installers run from the checkout. [Back to the catalogue](REFERENCE.md).

- [CLI scripts (bin/)](#cli-scripts-bin)
- [engraph helpers](#engraph--helpers)
- [Repo scripts (scripts/)](#repo-scripts-scripts)

---

## CLI scripts (bin/)

### `pstack-budget-statusline`

Shows model and plan usage in the statusline, and picks a model budget tier for new sessions.

| When it runs | Every statusline refresh (`statusLine` in settings) |
|---|---|
| **Disable** | Remove the `statusLine` entry |
| **Source** | [`bin/pstack-budget-statusline`](../bin/pstack-budget-statusline) |

<details>
<summary>Details and examples</summary>

- Prints model, 5-hour and 7-day plan usage: `Opus | 5h 42% | 7d 31% | pstack large`.
- Rewrites `~/.claude/rules/pstack-models.md` from the higher of the two: under 50% large, under 80% medium, else small.
- With no rate-limit data it prints `usage n/a` and leaves the rule alone.
- `PSTACK_RULE` overrides the rule path. Hand edits to that rule are overwritten.

</details>

### `safe-worktree-remove`

Removes a worktree only when nothing uses it. Never passes `--force`.

| When it runs | You or an agent run it after a PR merges |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/safe-worktree-remove`](../bin/safe-worktree-remove) |

<details>
<summary>Details and examples</summary>

Refuses:

- the main checkout, or a locked worktree
- dirty or untracked changes
- commits that are not pushed, not on the default branch and not in a merged PR
- any process whose cwd is inside it

`safe-worktree-remove ../repo-task --branch` removes the worktree and deletes its branch. Needs `/proc` or `lsof` for the in-use check.

`safe-worktree-remove --sweep [--dry-run] [<repo-path>]` clears a repo of finished worktrees. It prunes worktrees whose directory is gone, asks GitHub once for the merged PRs, and removes a linked worktree only when its branch has a merged PR whose head commit is the worktree's HEAD (same refusals as above, never `--force`; the local branch goes too). Detached HEADs, branches with no merged PR, open or closed PRs and worktrees with work added after the merge are kept. It prints `removed|would remove <path>` or `kept <path>: <reason>` per worktree, then `sweep: <n> removed, <n> kept, <n> pruned`. `--dry-run` changes nothing. Needs `gh` and `jq`; exits 1 when `gh` fails.

</details>

### `repo-bootstrap`

Applies the fleet GitHub defaults to an existing repo, or sets up only the CI Claude review.

| When it runs | Once per repo, by hand |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/repo-bootstrap`](../bin/repo-bootstrap) |

<details>
<summary>Details and examples</summary>

**Default mode** (through `gh api`, idempotent):

- read-only Actions token, selected actions only, fork-PR approval
- squash-only merges with branch auto-delete
- secret scanning and push protection, private vulnerability reporting, Dependabot alerts
- the `REVIEWED` label and a `protect-main` ruleset

Example: `BOOTSTRAP_CHECKS="test (ubuntu-latest),public-safety,gitleaks" repo-bootstrap owner/repo --public`.

| Flag or env | Meaning |
|---|---|
| `--dry-run` | Print the writes, make none |
| `--public` | Warn on self-hosted runners; in review mode, refuse them |
| `BOOTSTRAP_ACTIONS` | Allowed actions, default `astral-sh/setup-uv@*,gitleaks/gitleaks-action@*` |
| `BOOTSTRAP_CHECKS` | Required checks; without it the required-checks rule is skipped |

**Review mode** (`repo-bootstrap owner/repo --review`):

- Ensures the `REVIEWED` label exists.
- Merges the pinned `claude-code-action` and its nested `setup-bun` into a `selected` actions allowlist without dropping existing patterns.
- Opens a PR adding `.github/workflows/review.yml` if missing.
- Sets `CLAUDE_CODE_OAUTH_TOKEN` from the env via stdin, never echoed, only when the repo has no such secret; with no env value it prints a `fix:` line instead.
- Pins the caller to the full SHA of `BOOTSTRAP_REVIEW_SRC` HEAD (or `BOOTSTRAP_REVIEW_REF`; only a 40-hex result is accepted), with `tools-ref` set to the same SHA and a job-level fork guard.
- Private repos: `BOOTSTRAP_REVIEW_RUNS_ON` (label or JSON) wins. Unset or `auto` queries the repo's runners and picks the single `nuc-*` label, else `nuc`, else `ubuntu-latest` with a printed note.
- Public repos (or `--public`, or detected via `gh repo view`) always get `ubuntu-latest`.
- A `skip-changelog` label, if the repo has one, is applied to the caller PR.

**Update mode:** if the caller already exists on the default branch, or a `NO-TICKET-claude-review` PR is open, the new caller is rendered and compared.

- A difference opens `NO-TICKET-claude-review-harden` with a `[NO-TICKET] ci: harden Claude review caller (pin SHA, fork guard)` PR, or updates the open caller PR's branch and comments.
- Identical prints `ok`. Only `review.yml` is touched.

Tests: `tests/bootstrap_test.sh`, `tests/review_test.sh`. Walkthrough: [operations.md](operations.md#new-repo).

</details>

### `review-rollout`

Turns on the CI Claude review across many repos and prints a summary table.

| When it runs | By hand, when enabling the review on more repos |
|---|---|
| **Disable** | Per repo, delete its `.github/workflows/review.yml` |
| **Source** | [`bin/review-rollout`](../bin/review-rollout) |

<details>
<summary>Details and examples</summary>

- Runs `repo-bootstrap <repo> --review` on each repo, adding `--public` for public ones.
- Continues past failures, then prints a repo / label / allowlist / caller / secret table.
- `CLAUDE_CODE_OAUTH_TOKEN=... review-rollout owner/a owner/b`.
- Same env as `repo-bootstrap --review`.
- Re-running over repos with an existing caller opens or refreshes hardening PRs.

</details>

### `review-pin-bump`

Bumps the `claude-review` pin in each fleet repo's `review.yml` by PR, touching only the pin lines.

| When it runs | By hand, after the reusable workflow changes on main |
|---|---|
| **Disable** | Don't run it; close an open `NO-TICKET-review-pin-*` PR |
| **Source** | [`bin/review-pin-bump`](../bin/review-pin-bump) |

<details>
<summary>Details and examples</summary>

- `review-pin-bump [--ref <ref>] [--dry-run] [--repos owner/a,owner/b | owner/repo...]`; no repos reads `FLEET_FILE` or `~/.config/do-no-work/fleet.txt`.
- Rewrites the SHA on the `uses:` line (dropping any trailing comment; it never writes one), `tools-ref`, and the owner of a renamed repo. Everything else in `review.yml` stays byte-identical.
- Repo with a `changelog.d/` directory on its default branch: adds the fragment `changelog.d/chore-N.md` (one line, no ID) and never writes `CHANGELOG.md` on any branch; N is one above the highest `chore-N` in `CHANGELOG.md`, the default branch's fragments and the fragments other open PRs add (IDs are read as decimal numbers, so `chore-09` is 9 and the next is `chore-10`; this holds for the CHANGELOG path too). Otherwise adds one `chore-N` line to the repo's `CHANGELOG.md` (under `Unreleased`, else the first `## ` heading, else at the end; N is the highest `chore-N` + 1), read raw and written as JSON on stdin; no CHANGELOG: `[NO-TICKET]` and no write. Commit and PR title: `[chore-N] ci: bump claude-review to do-no-work <short>`.
- PR body passes the fleet `pr-template` check: `## Why` starts with the ID, `## Proof` is the source commit subject plus SHA grep counts in a `<details>` block.
- Reads file bodies with the raw media type only (the plain contents API returns an empty `content` over 1 MB). Refuses to write on an empty body, a CRLF file, a changed line count, a change outside the pin lines, or when `uses:` and `tools-ref` do not both end up at the target (`lockstep-after`).
- Fails a repo whose `uses:` and `tools-ref` SHAs differ (`lockstep`); skips repos with no caller, a local `uses: ./`, or that are archived (`skip(archived)`).
- Opens `NO-TICKET-review-pin-<short>`, refreshes it if open (files, title and body; the changelog line or fragment is added once and keeps its number), reports other open pin PRs as `stale-pr=<url>`.
- In a `changelog.d/` repo an existing pin branch is superseded when its changes since it forked include `CHANGELOG.md` (a PR from an older version of this tool), when it adds more than one `chore-N` fragment, or when the `chore-N` fragment it adds has the number of a default-branch fragment, an ID in the default branch's `CHANGELOG.md` or a fragment of another open PR. The tool writes nothing to that branch, never edits or closes its PR and prints `superseded=<PR URL, or the branch when it has no open PR> (<reason>)`; the old PR also shows as `stale-pr=<url>` for the owner to close.
- In a `changelog.d/` repo the pin branch is chosen from the open PRs of the series `NO-TICKET-review-pin-<short>`, `-2`, `-3`, ...: the one with the highest suffix that is not superseded is refreshed in place, even when lower names were deleted. With no usable open PR the bump goes to the first name of the series that has no open PR and whose branch is absent (created) or present and not superseded (reused, PR opened from it), with a newly allocated fragment when the branch adds none. A failed read of an existing pin branch's changes fails the repo (`fragment`) with no write.
- A pin-branch lookup that fails with anything but a 404 fails the repo with no write (`fragment` in a `changelog.d/` repo, else `branch`); the branch is never taken as absent. A `changelog.d/` repo also fails, with the reason on stderr, at the most the API returns: 100 open PRs or 100 files in one open PR (`pr-list`), 1000 `changelog.d/` entries (`read-fragments`), 300 changed files on a pin branch (`fragment`).
- Prints a repo / from / to / result / pr table; exit 1 if any repo failed.
- `--dry-run` prints the planned calls and the diff and writes nothing.

Tests: `tests/review_pin_bump_test.sh`.

</details>

### `dnw-doctor`

Read-only check of the live install against the repo. Every problem comes with a `fix:` line.

| When it runs | By hand after pulling |
|---|---|
| **Disable** | Don't call it. It never edits settings |
| **Source** | [`bin/dnw-doctor`](../bin/dnw-doctor), mapping shared with `install.sh` via [`scripts/install-manifest.sh`](../scripts/install-manifest.sh) |

<details>
<summary>Details and examples</summary>

Checks:

- missing or stale installed files
- hooks from `settings.example.json` not wired into `~/.claude/settings.json`
- missing `statusLine` or deny rules
- git identity, the shell rc source line, tools on PATH (`gh jq git node uv gitleaks shellcheck perl openssl curl`; `perl` is how `team-dispatch` puts each check in its own session, and `openssl` and `curl` mint the engineer's GitHub App token; all three ship with macOS and most Linux distributions)
- the [`dnw-drive`](#dnw-drive) runtime: `ok tools drive runtime <key>`, or a warning with the fix `dnw-drive setup` when none was ever built (`missing`) or none matches the installed engine (`stale`). It never fails, and never starts a browser or calls `npm`
- the overlay: ignored non-overlayable files, shadowed repo files that changed since seeding, missing provenance (see [Personal overlay](install.md#personal-overlay))
- the team timers, only when a [team config](config.md#team_config_dirconfigjson) exists: `ok team next librarian <time>, miner <time>` (plus `gc <time>` when `team-schedule next` reports a `gc` key) from `team-schedule next`, or a warning with the fix `team-schedule install` when the librarian, miner or gc timer has no next run (`dispatch` is not checked; launchd cannot report it). When `team-schedule next` itself fails it warns with the reason, and the fix is `team-schedule install` only when the reason says to run it (no timer installed, or only the launchd dispatch agent loaded). It never fails and never changes the schedule

Output: `ok installed 43 files match the repo and overlay`, or `warn settings hook missing under PreToolUse: ...` with its fix.

| Flag | Meaning |
|---|---|
| `--json` | Machine output |
| `--repo DIR` | Check another checkout |

Exit 1 on any `fail`.

</details>

### `dnw-guard-stats`

Shows which guard hooks fire most, from the [decision log](hooks.md#decision-log).

| When it runs | By hand |
|---|---|
| **Disable** | Don't call it. It only reads the log |
| **Source** | [`bin/dnw-guard-stats`](../bin/dnw-guard-stats) |

<details>
<summary>Details and examples</summary>

```
$ dnw-guard-stats
COUNT  HOOK             RULE          DECISION
3      autonomy-gate    push-main     deny
1      gate-self-merge  not-reviewed  ask
```

| Flag | Meaning |
|---|---|
| `-d`, `--days N` | Look back N days (default 7) |
| `-h`, `--help` | Usage |

- Reads `${CLAUDE_GUARD_LOG:-~/.claude/guard-log.jsonl}`. A missing log prints `no guard log at <path>` and exits 0.
- Unparseable lines are skipped and counted on stderr.
- A rule that fires often on harmless commands is a guard bug to fix. Needs `jq`.

</details>

### `dnw-apply`

Installs merged main onto this machine, and alerts you when a guard hook changed.

| When it runs | Claude runs it after do-no-work merges to main; you can too |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/dnw-apply`](../bin/dnw-apply) |

<details>
<summary>Details and examples</summary>

1. Refuses (exit 2) unless the checkout is clean, on the default branch, and fast-forwards to `origin/<default>`. So only code that passed CI and review is installed.
2. Seeds the overlay once from the newest `~/.dotfiles-backup/*`, only if no overlay exists.
3. Runs `install.sh --no-deps`, with `--copy` if `~/.claude/hooks/autonomy-gate.sh` is a regular file.
4. Rebuilds the [`dnw-drive`](#dnw-drive) runtime when some `deps/*/READY` exists and none matches the newly installed engine: runs `dnw-drive setup` and prints `drive runtime: rebuilt <key>`, or `drive runtime: setup failed, run dnw-drive setup` (a warning; it does not change the exit code). A machine that never ran setup is left alone.
5. Runs `dnw-doctor`.
6. Records HEAD in `${XDG_STATE_HOME:-~/.local/state}/do-no-work/applied`.

Output: `applied 1a2b3c4..5d6e7f8, 3 files changed, overlay seeded no, guard change no, doctor 0 fail / 1 warn`.

**Guard alert.** If `autonomy-gate.sh`, `autonomy_gate.py`, `autonomy-toggle.sh`, `gate-self-merge.sh`, `openspec-autonomy.sh`, `push-guard.py`, `settings.example.json`, or a software-team file that decides what an unattended agent may do (`bin/team-dispatch`, `bin/team-lib.sh`, `bin/team-authority.sh`, `claude/agents/eng.md`) changed since the last applied commit:

- it appends `<ISO time> <old>..<new> <files>` to `audit.log` in the same state dir
- it DMs you `do-no-work applied <old>..<new>: guard hooks changed: <files>. Audit: <path>` through `claude-notify.sh --message`
- a failed DM only warns
- the first run on a machine has no recorded commit, so it never alerts

Exit is doctor's code: 0 ok, 1 fails.

| Flag or env | Meaning |
|---|---|
| `--repo DIR` | Checkout to apply; default is the one the script resolves to |
| `--dry-run` | Checks and plan only; fetches but does not fast-forward or write. The plan ends with `would rebuild drive runtime: yes|no` |
| `DOTFILES_SKIP_UPSTREAM` | Defaults to 1 here |

Needs the `claude-notify` env file for DMs. Test: `tests/apply_test.sh`.

</details>

### `review-pass`

Records an independent reviewer PASS on a PR's head commit so `gate-self-merge` can allow a merge of a PR whose `REVIEWED` label did not come from CI.

| When it runs | By hand, after an independent reviewer agent passes the final head |
|---|---|
| **Disable** | Don't run it; the gate then asks as before |
| **Source** | [`bin/review-pass`](../bin/review-pass) |

<details>
<summary>Details and examples</summary>

- `review-pass <owner/repo> <pr> <sha> <verdict-file>... <reviewer-agent-id>`; `<sha>` is the full 40-character head and the id is the one the Agent tool returned for the reviewer (6 to 64 letters, digits, `_` or `-`).
- Refuses (exit 1, posts nothing) unless the file's last line starting `VERDICT` is exactly `VERDICT: PASS`, the file's last line starting `Review scope` is exactly `Review scope: full` (a delta re-review or a missing line is refused), the file's last line starting `Reviewed head` is exactly `Reviewed head: <sha>` (the `reviewer` card writes it from the sha in its prompt), and `<sha>` is the PR's current head. That stops an unedited verdict file from being reused on a later head by accident; a session can still edit the line. Bad usage, a bad id or a failed `gh` call exits 2.
- Review chain: several verdict files, or one chain file (first line `Review chain:`, then one path per line), replace the single file: `land.sh chain` (from `~/.claude/skills/land/`) must pass them (see [land](skills.md#land)), and the comment holds every link. A single full verdict is judged as above.
- Posts the verdict file as a PR comment whose first line names the head and the id, then a `success` commit status `independent-review` on `<sha>` with the description `independent reviewer PASS on <first 12 of sha> by <id>`. It never posts a failure; a missing status means unreviewed.
- What it cannot prove: that a reviewer ran. The id is a label the caller types (only its shape is checked), the head line is text a session can edit, and the status is created by the login the gate trusts, which is the session's own. What they add is a record to check afterwards (the id against the session's subagent transcripts) and a refusal of an unedited verdict file on the wrong head.
- Merge afterwards: add `REVIEWED`, then `gh pr merge <pr> -R <repo> --squash --match-head-commit <sha>`; the gate asks without `--match-head-commit`. The status is accepted only when your own `gh` login created it and its description has the id, and `autonomy-gate` asks on a hand-posted `gh api .../statuses/` write (a tripwire, not a boundary). See [Operations](operations.md).

Test: `tests/review_pass_test.sh`.

</details>

### `ci-wait`

Blocks until a PR's checks finish, and exits 1 on any failure.

| When it runs | You or an agent run it after a push |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/ci-wait`](../bin/ci-wait) |

<details>
<summary>Details and examples</summary>

- Polls and prints each result: `ci-wait 42 -R owner/repo` prints `test (ubuntu-latest): success` and so on.
- Exit 0 only if all passed (success, skipped, neutral). Exit 1 on failure, timeout or no checks. Exit 2 on bad usage.
- A GitHub rate limit does not end the wait: it prints `ci-wait: rate limited, waiting until <UTC time>`, sleeps until the graphql reset from `gh api rate_limit` (60 s after a secondary limit) and polls again. The reported reset is a hint, not a promise, so under a primary limit it polls again at least every `CI_WAIT_LIMIT_RECHECK` seconds, and it never sleeps past `CI_WAIT_TIMEOUT`: at the timeout it prints the last check results it read and exits 1 with `timed out after <N>s (rate limited until <time>)`, or `(still rate limited after the reported reset <time>)` when that reset has passed; call it again then.
- An env value that is not a whole number of seconds exits 2 and names the variable.
- A foreground call never waits past 270 s, so a subagent's 5-minute prompt cache survives. Run `CI_WAIT_TIMEOUT=270 ci-wait <PR>` with a Bash timeout of 300000 and call it again on `timed out` (exit 1, never a pass). A larger `CI_WAIT_TIMEOUT`, the 1200 s default included, is lowered to 270 and a line on stderr names the background form. For a longer wait run `CI_WAIT_BACKGROUND=1 ci-wait <PR>` with `run_in_background`. Never use `gh pr checks --watch`: it has no timeout.
- A `CI_WAIT_BACKGROUND` value other than `1` or `0` exits 2.

| Env | Default |
|---|---|
| `CI_WAIT_TIMEOUT` | 1200 s, capped at 270 s unless `CI_WAIT_BACKGROUND=1` |
| `CI_WAIT_BACKGROUND` | unset (foreground); `1` keeps a timeout above 270 s |
| `CI_WAIT_INTERVAL` | 15 s |
| `CI_WAIT_EMPTY_GRACE` | 60 s of waiting for checks to appear |
| `CI_WAIT_SECONDARY_WAIT` | 60 s of waiting after a secondary rate limit (GitHub asks for at least a minute; lower it only in tests) |
| `CI_WAIT_LIMIT_RECHECK` | 60 s at most between polls under a primary rate limit |

Test: `tests/ci_wait_test.sh`.

</details>

### `pr-wait-merged`

Waits until a PR is merged. With a merge queue, `gh pr merge` only enqueues the PR.

| When it runs | You or an agent run it after `gh pr merge` on a repo with a merge queue |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/pr-wait-merged`](../bin/pr-wait-merged) |

<details>
<summary>Details and examples</summary>

- `pr-wait-merged owner/repo 42` polls GraphQL (`state`, `isInMergeQueue`) and prints `pr-wait-merged: owner/repo#42 merged`.
- Exit 0 merged. Exit 1 closed, or dequeued and still OPEN (GitHub leaves an ejected PR open): report it, never count it as merged. Exit 2 on usage errors, a `gh` failure, a missing PR or the timeout.

| Env | Default |
|---|---|
| `PR_WAIT_TIMEOUT` | 3600 s, the queue's check timeout |
| `PR_WAIT_INTERVAL` | 15 s |
| `PR_WAIT_DEQUEUE_GRACE` | 30 s an OPEN PR may stay out of the queue before it counts as dequeued |

Test: `tests/pr_wait_merged_test.sh`.

</details>

### `pr-proof`

Runs a test command, or reads a saved output file, and prints the PR body's Proof block: one summary line with the real counts and the head SHA, then the full output folded in `<details>`. Never type the counts by hand.

| When it runs | By hand or by the `implementer` and `eng` agents, on the final head, before the PR body is written |
|---|---|
| **Disable** | Stop calling it; nothing else depends on it |
| **Source** | [`bin/pr-proof`](../bin/pr-proof) |

<details>
<summary>Details and examples</summary>

- `pr-proof -C <worktree> -- ./tests/run-all.sh` prints `80 ok, 0 FAIL, exit 0, head 1571ba7aa12c`, a blank line, then `<details><summary>Full output</summary>` holding the command, the output and a footer `pr-proof: <the summary line>`. `-C DIR` runs the command and reads the head in `DIR`; `--sha SHA` overrides the head; `--file FILE` reads saved output (no `exit` field).
- Counts come from the output, in this order: the result rows of a `run-all.sh` table (`pass` and `covered` are ok, `skip` is ignored), a pytest or jest summary (summed when several), the `ℹ pass N` / `ℹ fail N` blocks of `node --test` (summed over blocks), `Results: N passed, M failed` or bare `N passed, M failed` lines (summed), `ok` and `PASS:` lines, with `FAIL`, `FAIL:` and `not ok` lines as failures. The ok count comes from the first form found, so passes are not counted twice; the FAIL count is the largest any form gives, so no summary hides a failure another form printed (the run-all table included). `FAIL` and `FAIL:` lines count one each; `FAIL: 0` and numeric `PASS: N` totals lines are ignored. Output with none of these prints nothing and exits 2.
- A dirty tree is marked `(dirty tree)` after the head. Output over 40000 bytes keeps its first 100 and last 400 lines and, if that is still over 40000 bytes (or it had 500 lines or fewer), its first 10000 and last 30000 bytes, and says how much it elided. `-C` is the worktree whose head is stamped; without it the current directory is used.
- Exit status is the command's, or 1 when the output counts a failure.

Test: `tests/pr_proof_test.sh`.

</details>

### `pr-push`

Reruns `pr-proof` on the local head, rewrites the PR body's `## Proof` block in place and pushes, so the body CI's review reads when the push event fires names the head being pushed.

| When it runs | By hand or by the `implementer` agent, for every push after the first |
|---|---|
| **Disable** | Stop calling it; `git push` and a hand-made body refresh still work |
| **Source** | [`bin/pr-push`](../bin/pr-push) |

<details>
<summary>Details and examples</summary>

- `pr-push -C <worktree> -R <owner/repo> -- ./tests/run-all.sh` runs the command through `pr-proof --sha <local head>` with `GOFLAGS` extended by `-count=1` (so Go output is never `(cached)`), replaces only the summary line and the `Full output` details block that `pr-proof` wrote (a details block outside a code fence, closed before the next unfenced `<details>`, that holds a `pr-proof: <summary>` footer or directly follows a summary line such as `3 ok, 0 FAIL, exit 0, head abc123`), keeps every other line of the Proof section (tables, receipts, other details blocks, the declared-untested list) and every other section, inserts the whole block under the `## Proof` heading when there is none, so a second run gives the same body, then pushes exactly the stamped commit with `git push -u origin <head>:refs/heads/<branch>`. `--pr N` picks the PR; the default is the one for the current branch.
- Refuses with a non-zero exit, before any edit or push, when the tree is dirty, the proof run fails or counts nothing, or the body has no `## Proof` section. If `git push` fails after the body edit, it says so.

Test: `tests/pr_push_test.sh`.

</details>

### `pr-preflight`

Runs the builder's pre-push checks on a branch against its base and prints one `ok`, `FAIL` or `skip` line per finding, so a missing OpenSpec change, changelog fragment or exec bit is found before a review round, not in one.

| When it runs | By hand, before the first review of a branch; no agent card or hook calls it yet |
|---|---|
| **Disable** | Stop calling it; nothing else depends on it |
| **Source** | [`bin/pr-preflight`](../bin/pr-preflight) |

<details>
<summary>Details and examples</summary>

- `pr-preflight -C <worktree> --base origin/main` reads `git diff <base>...HEAD` and ends with `pr-preflight: N FAIL` (plus `, K skipped`). Exit 0 when nothing failed, 1 when a check failed, 2 for bad arguments, a directory outside a git repo, or a base that does not resolve or shares no merge base with HEAD.
- `openspec` (only in a repo with `openspec/config.yaml`): fails when `pr-size`'s code-line count is over 50, or when the diff changes any file under `claude/hooks/`, `claude/agents/`, `claude/skills/`, `claude/rules.d/`, `.github/workflows/` or `claude/settings.example.json` at any size, and the diff has no OpenSpec change. So a one-line edit to an agent card or a skill asks for a change folder. An OpenSpec change is a file the diff adds or changes in `openspec/changes/<id>/`, or a file it adds under `openspec/changes/archive/` (an archive move). Deleting a change folder, or editing a change that is already archived, does not count.
- `openspec-validate`: runs `openspec validate <id> --strict` for each such change folder; when `openspec` is not installed it prints a `skip` line naming the folders, never `ok`.
- `changelog`: `scripts/changelog.sh check` passes and the diff adds a `changelog.d/<type-N>.md` fragment.
- `exec`: each added file under `bin/` or `scripts/` that starts with `#!` is mode 100755 in the index, and each added `bin/` command (not `*.sh`, not in a subfolder) is named in `README.md` as a whole word.

Test: `tests/pr_preflight_test.sh`.

</details>

### `token-ledger`

Reads local Claude Code transcripts and prints what they cost: $ per role and model, cache hit rate, the cost of cache rebuilt after it expired (by role), and $ per merged PR. It is the before and after measure for a token-saving change.

| When it runs | By hand, for example weekly with `--tsv` appended to a trend file |
|---|---|
| **Disable** | Stop calling it; nothing else depends on it |
| **Source** | [`bin/token-ledger`](../bin/token-ledger) |

<details>
<summary>Details and examples</summary>

- Python 3, standard library only. Read-only: it writes no file and sends no transcript content anywhere.
- `token-ledger --days 7 --merged-prs auto` reports the last 7 days. `--since` and `--until` take ISO timestamps (no zone means UTC), `--projects DIR` replaces `~/.claude/projects`, `--tsv` adds a header and one tab-separated row (day, total, read, write, output, miss, merged_prs).
- Only files modified at or after the window start are read. Main transcripts are role `main`; subagent transcripts take `agentType` from the sibling `agent-*.meta.json`, or `subagent:unknown`.
- One request per `requestId` (else `message.id`), also across files (a resumed session copies earlier requests): the first line's timestamp and the last line's usage within the older file that holds it; a later copy is ignored.
- Prices are the `PRICES` table at the top of the script: list price in $ per million tokens on the date written, matched by model id substring. They are not what a subscription plan is billed. A model with no entry is counted under "unpriced requests", never priced by guess; edit the table when a model or a price changes.
- A cache write is `first` (first request of a file), `miss` (gap to the previous request over 300 s, or over 3600 s when it wrote any 1-hour cache) or `incremental`. Miss cost is reported by role; it is not attributed to the tool that ran before it.
- Hit rate is cache read over read, write and uncached input.
- `--merged-prs N` prints the total over N. `--merged-prs auto` counts `gh search prs --merged --author @me --merged-at <since day>..<until day>` (UTC days, both inclusive, so the count can span slightly more than the window), with `AI_AGENT` and `CLAUDECODE` removed from gh's environment; a gh failure, or a result at gh's 1000 limit, exits non-zero with a message, never a 0.
- Columns: `runs` is transcript files per model, `calls/run` and `peakK` are nearest-rank p50/p90 over runs, `firstK` is the mean context (read, write and input tokens) of a run's first call on that model.
- A line that is not JSON is skipped and the count is printed (`skipped transcript lines`). A line that is not an object, a bad `message`, `usage` or timestamp stops the run with the file and line. A bad `--since`, `--until`, `--days` or `--projects` is a usage error.

Test: `tests/token_ledger_test.sh`.

</details>

### `pr-size`

Counts a PR's changed lines and fails over the limit (500 code lines, 1000 test lines). The CI check, the engineer's pre-PR check and the `pre-push` hook are this one script.

| When it runs | CI, as `pr-size / check` ([`pr-size`](config.md#pr-size)) on every PR event; `team-dispatch` tells each engineer to run `pr-size local` before it opens a PR |
|---|---|
| **Disable** | Delete `.github/workflows/pr-size.yml` and `pr-size-check.yml`; set `eng_allowed_tools` to a non-empty list without `Bash(pr-size:*)` (it replaces the default list) |
| **Source** | [`bin/pr-size`](../bin/pr-size) |

<details>
<summary>Details and examples</summary>

- `pr-size event "$GITHUB_EVENT_PATH"` takes the PR number from the event payload and reads the file counts and labels from the API at run time, so a re-run after adding the label sees it. It counts `additions + deletions`, skipping `changelog.d/*`, `openspec/changes/*` and the `exclude` globs of [`.github/pr-size.conf`](config.md#pr-size) as it is at the PR's base commit, so a PR cannot loosen its own check.
- `pr-size local [BASE]` counts `git diff -z BASE...HEAD` the same way (config at `BASE`), for a branch with no PR yet. `BASE` defaults to `origin/HEAD`. On a branch that has an open PR, `local` also reads the labels of the open PR whose head is that branch (`gh pr list --head BRANCH --state open`, so a numeric branch name is never taken as a PR number and a closed or merged PR never counts) and honours `large-pr`; no open PR means no override, and a `gh` failure or more than one open PR exits 2 (never a pass).
- `pr-size pre-push` is the hook: `.pre-commit-config.yaml` runs it at the `pre-push` stage and lists `pre-push` in `default_install_hook_types`, so the `precommit-install` session hook installs it. pre-commit runs hooks for the first non-deleted ref of a push only and does not forward the pre-push stdin, so it counts the one sha in `PRE_COMMIT_TO_REF` and takes the PR from `PRE_COMMIT_REMOTE_BRANCH` (the branch the push updates, so `git push origin wip:feature-x` looks up `feature-x`). It counts against `origin/HEAD` first and exits 0 without calling `gh` when within both limits, so a small push needs no GitHub login. Only when over a limit does it look up the PR: with one open PR it recounts against that PR's base (`origin/<baseRefName>`, as CI does, so a stacked PR is not charged for its parent), honours `large-pr`, and fails the push only when over a limit without the label. With no open PR yet it counts against `origin/HEAD`, prints the over-limit summary as a warning and lets the push through, because the label cannot exist before the PR; `pr-size / check` gates the PR once opened. Exit 2 (push fails): no sha, a `gh` failure, two open PRs for the branch, or a PR base with no remote ref.
- Lines in files matching a `test` glob (default `tests/*_test.sh`) are counted apart against `test_limit` (default 1000) and both totals are printed. Anything else under `tests/` (`*_lib.sh`, `*_fixture.sh`, `run-all.sh`) counts as code. The `large-pr` label lifts either cap.
- Exit 0 within both limits or overridden by the `large-pr` label, 1 over either, 2 when the PR cannot be counted (API error, file list shorter than `changed_files`, unknown config key). An unreadable PR is never a pass.
- Config keys: `limit N`, `test_limit N`, `test GLOB`, `label NAME`, `exclude GLOB`. A glob is a shell `case` pattern over the whole path, so `*` also matches `/`. `label` cannot be `REVIEWED`, `needs-human`, `ready`, `claimed:eng`, `question`, `epic` or `role:*` (any case): automation sets those.

Test: `tests/pr_size_test.sh`.

</details>

### `fleet`

Lists open PRs across many repos with checks, `REVIEWED` and merge state.

| When it runs | You or an agent run it after a fan-out |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/fleet`](../bin/fleet) |

<details>
<summary>Details and examples</summary>

| Subcommand | Does |
|---|---|
| `prs` | Table of open PRs: checks pass/fail/pending, REVIEWED, merge state, ready? |
| `watch` | Polls until no check is pending, then prints the table and the first `##[error]` line of each failing check. Exit 0 all ready, 1 not all ready, 2 timeout |
| `ready` | Prints only ready PRs as `owner/repo#N` |

- There is no merge subcommand. Merge one PR per `gh` call, so the merge gate checks each.
- Typical use: `fleet watch --head 'NO-TICKET-*'`, then `fleet ready`.
- Filters: `--author`, `--label`, `--head <glob>`. `--json` on `prs` and `watch`.
- Repo list: `--repos owner/a,owner/b`, else `FLEET_FILE` (default `~/.config/do-no-work/fleet.txt`, one `owner/repo` per line, `#` comments). Format in [`examples/fleet.txt`](../examples/fleet.txt).
- `--timeout` (1500 s), `--interval` (30 s).
- Test: `tests/fleet_test.sh`.

</details>

### `fleet-digest`

Prints the owner's daily merge digest and weekly spot-check across many repos; read-only, stdout is the whole message.

| When it runs | A scheduled runner or you, once a day (`daily`) and once a week (`spotcheck`) |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/fleet-digest`](../bin/fleet-digest) |

<details>
<summary>Details and examples</summary>

| Subcommand | Does |
|---|---|
| `daily [--since <YYYY-MM-DD or YYYY-MM-DDTHH:MM:SSZ>]` | `Merged since` (default 24 h ago): one line per merged PR with `revert: gh pr revert N -R owner/repo`; `Holds:` PRs waiting on your yes; `Cards waiting:` PRs missing an intent card; `Errors:`. Empty sections are omitted; with nothing at all it prints `Nothing merged or on hold since <since>.` |
| `spotcheck [--days 7] [--seed N]` | One random merged PR from the last N days with its revert line, skipping PRs whose current intent card says Tier veto, hold or ask. `--seed` makes the pick repeatable. With none: `No auto-merged PRs in the last N days.` |

- Reads each open non-draft PR through `land.sh check` (`LAND_SH`, default `~/.claude/skills/land/land.sh`, with `LAND_UNKNOWN_TRIES=1`) and uses only its last line.
- A `land.sh` exit of 2 for one PR goes under `Errors:` and the run continues. A failing `gh pr list` also goes under `Errors:` and the exit code is 2.
- Repo list: `--repos owner/a,owner/b`, else `FLEET_FILE` (default `~/.config/do-no-work/fleet.txt`), as for `fleet`.
- Test: `tests/fleet_digest_test.sh`.

</details>

### `callrec`

Starts and stops an OBS recording from WSL, then transcribes it.

| When it runs | `callrec start`, `callrec stop [--no-transcribe]`, `callrec status` |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/callrec`](../bin/callrec), [`lib/obsws.ps1`](../lib/obsws.ps1) |

<details>
<summary>Details and examples</summary>

- Records mic and desktop audio over obs-websocket, then runs `transcribe` on the file.
- `callrec start` before a call, `callrec stop` after. The transcript lands next to the recording.
- Windows and WSL only. Needs OBS with the websocket server on port 4455. Uses `lib/obsws.ps1`.
- Password from `OBS_WS_PASSWORD`, OBS's own config, or `pass`.
- Other env: `CALLREC_OBS_DIR`, `CALLREC_REC_DIR`, `CALLREC_OBS_WS_CONFIG`, `CALLREC_SETTLE_SECS`.

</details>

### `transcribe`

Wraps the local Parakeet CPU transcriber.

| When it runs | By hand, or from the `call` skill |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/transcribe`](../bin/transcribe) |

<details>
<summary>Details and examples</summary>

- Runs `uv run --project ~/parakeet python ~/parakeet/transcribe.py "$@"`.
- `transcribe --last` or `transcribe recording.mkv`.
- The Parakeet install at `~/parakeet` is not automated and not in this repo.

</details>

### `pasteimg`

Saves the Windows clipboard image to a file and prints its WSL path, so Claude Code can read it.

| When it runs | After a Win+Shift+S snip |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/pasteimg`](../bin/pasteimg) |

<details>
<summary>Details and examples</summary>

- `pasteimg` prints `.../Pictures/Screenshots/clip.png`. Mention that path in the prompt.
- `PASTEIMG_OUT` sets the output file. `WIN_HOME` overrides the Windows home.
- WSL only.

</details>

### `chrome-devtools-mcp-gated`

Starts the real Chrome DevTools MCP only in your UI repos, and a no-tool stub elsewhere, to save memory.

| When it runs | As the MCP server command in your MCP config |
|---|---|
| **Disable** | Point your MCP config at `chrome-devtools-mcp` directly, or remove it |
| **Source** | [`bin/chrome-devtools-mcp-gated`](../bin/chrome-devtools-mcp-gated) |

<details>
<summary>Details and examples</summary>

- Runs `chrome-devtools-mcp` headless and isolated when the working directory matches your UI repo glob.
- In `~/Github/site-ui` it starts Chrome. In any other repo it answers `initialize` and `tools/list` with nothing.
- `CHROME_MCP_REPO_GLOB`: a `case` pattern, default `$HOME/Github/*-ui*`.
- `CHROME_BIN`: Chrome binary.

</details>

### `dnw-verify`

Runs a repo's verify skill and writes a receipt: the engineer's definition of done. See [Software team](team.md#verify-receipts).

| When it runs | An engineer or the `implementer` runs it before opening a PR (`dnw-verify` and `pr-size` are in its default allowlist); you can run it by hand in any repo |
|---|---|
| **Disable** | Don't call it; set `eng_allowed_tools` to a non-empty list without `Bash(dnw-verify:*)` |
| **Source** | [`bin/dnw-verify`](../bin/dnw-verify) |

<details>
<summary>Details and examples</summary>

`dnw-verify --feature "<what was verified>" [--skill <name>] [--timeout <seconds>]`, `dnw-verify --check`

- Finds `.claude/skills/verify-<app>/` with a `SKILL.md` (the pstack `create-verification-skill` layout under Claude Code). `--check` prints `verify skill: <path>` or `no verify skill` and runs nothing (exit 0 or 1). Several skills need `--skill <name>`.
- Runs, from the repo root, `scripts/launch.sh`, `doctor.sh` (only after launch passed), `drive.sh` and every `drive-*.sh` (only after doctor passed), then copies the evidence and runs `cleanup.sh`, which always runs. Each script gets `--timeout` seconds (default 600, or `DNW_VERIFY_TIMEOUT`); a hung script and its children are killed and the step is `timeout`.
- Evidence is everything under `.verify-evidence/` after the drives. Before launch, whatever was already there (never `.state/`) is moved to `.claude/team/verify/<timestamp>/leftover/`, so an old file of the same name cannot pass for this run's. The rest is copied to `.claude/team/verify/<timestamp>/evidence/` before cleanup, so a cleanup that deletes it cannot take the proof. Step output is kept as `<step>.log` beside it.
- A missing step, a failed step, a step that did not run (`not-run`, with the reason) or an `evidence` step with nothing to copy (`none`) fails the run. Nothing is skipped silently. It runs the repo's own scripts with the engineer's rights: it is a runner and a record, not a sandbox.
- The receipt `.claude/team/verify/<timestamp>.json` holds `feature`, `commit`, `dirty`, `skill`, `steps` (name, script, status, exit, seconds, log), `evidence`, `leftover` (names moved aside), `overall_exit` and `result`. Paths are relative to the repo. The directory is added to the repo's `info/exclude` when git does not ignore it already.
- `INT`, `TERM` or `HUP` runs the skill's cleanup once and exits 130, 143 or 129 with no receipt.

```
$ dnw-verify --feature "export keeps column order"
verify: PASS  feature: export keeps column order
commit: 52b163b
skill: .claude/skills/verify-app
  launch  ok  exit 0  0s
  doctor  ok  exit 0  0s
  drive-main  ok  exit 0  0s
  evidence  ok  exit 0  0s
  cleanup  ok  exit 0  0s
receipt: .claude/team/verify/20261216T064526Z.json
evidence: 6 files
  .claude/team/verify/20261216T064526Z/evidence/20261216-051012/main-1440.png
  ...
```

Exit: 0 every step passed and evidence was kept, 1 a step failed, timed out or is missing or no evidence was produced (with `--check`: no skill), 2 usage or environment error, 3 no verify skill (stderr `no verify skill`, nothing ran, no receipt). Test: `tests/verify_test.sh`.

</details>

### `dnw-drive`

Drives a real Chromium against a local app. Its dependencies live in a runtime outside the repo, built once by `dnw-drive setup`.

| When it runs | By hand, or from a repo's verify skill |
|---|---|
| **Disable** | Don't run `dnw-drive setup`. Without a runtime every command but `--help`, `--version` and `setup` exits 2 |
| **Source** | [`bin/dnw-drive`](../bin/dnw-drive) (shim), [`drive/`](../drive/) (engine) |

<details>
<summary>Details and examples</summary>

**Setup and doctor**

`dnw-drive setup [--offline] [--no-browser]`, `dnw-drive doctor`, `dnw-drive --help`, `dnw-drive --version`

- The shim is bash and needs `node` 22.12 or later (and `npm` for `setup`). The engine is `$DNW_DRIVE_ENGINE`, else `~/.local/share/do-no-work/drive`, which `install.sh` places from [`drive/`](../drive/).
- The runtime key is the first 16 hex characters of the SHA-256 of the engine's `package-lock.json` followed by `src/runtime-deps.mjs`. A runtime is ready when `deps/<key>/READY` exists. Any command other than `setup`, `--help` and `--version` without a ready runtime exits 2 with `dnw-drive: runtime missing for this engine (key <key>); run dnw-drive setup`.
- `setup` copies `package.json`, `package-lock.json` and `runtime-deps.mjs` into `deps/<key>.tmp.<pid>/`, runs `npm ci --ignore-scripts --no-audit --no-fund` there (`--offline` adds `--offline`, which uses only the npm cache), then runs the runtime's own Playwright CLI to install Chromium's headless shell into `<runtime>/browsers` (`--no-browser` skips that). It writes `READY` last (key, node, Playwright version, browser revision, UTC date) and only then renames the directory into place, so a half-built runtime is never ready. It keeps the newest two `deps/*` entries and removes older ones, and removes `deps/*.tmp.<pid>` directories that a killed build left behind once they are a day old and their process is gone. Run again on a ready runtime it only re-checks the browser. It never runs `sudo` or Playwright's system-package installer: the doctor names missing system libraries instead.
- Exit: 0 ready, 1 a step failed (its output is shown), 2 no `node` or `npm`, `node` older than 22.12, a bad flag or no engine.
- On Git Bash every path handed to `node` or `npm` goes through `cygpath -w`.

```
~/.local/share/do-no-work/drive/        the engine (from drive/)
${DNW_DRIVE_HOME:-${XDG_DATA_HOME:-~/.local/share}/do-no-work/drive-runtime}/
  deps/<key>/                           package.json, package-lock.json, runtime-deps.mjs, node_modules/, READY
  browsers/                             PLAYWRIGHT_BROWSERS_PATH, shared by every runtime
```

- Disk: about 25 MB of `node_modules` per runtime, plus the browser download (roughly 110 to 140 MB compressed, shared). Delete the runtime directory to give it back.
- Offline: after `setup`, nothing the engine does reaches the network except the app under test and what that app loads. The lockfile pins every package by integrity hash, `npm ci` runs with `--ignore-scripts`, and the browsers come from Playwright's CDN, pinned by the Playwright version.
- `DNW_DRIVE_CHROME=<path>` runs that executable instead of the downloaded browser; use it with `setup --no-browser`. The doctor warns when its version is not the one this Playwright was built for.
- `dnw-drive doctor` prints one line each for the node version, the runtime key, the Playwright version, the browser and its version, a headless launch and the WebGL renderer, and exits 0 when none failed:

```
$ dnw-drive doctor
ok   node       25.8.1
ok   runtime    649daee7337048c7
ok   playwright 1.66.0
ok   browser    chromium-headless-shell 160.0.8195.19
ok   launch     headless
ok   webgl      ANGLE (Google, Vulkan 1.3.0 (SwiftShader Device (Subzero) (0x0000C0DE)), SwiftShader driver)
```

  A failed launch prints the cause and, when the browser could not load shared libraries, their names, so you can install them with your package manager.
- [`dnw-doctor`](#dnw-doctor) reports a missing or stale runtime without starting a browser; [`dnw-apply`](#dnw-apply) rebuilds it when the lockfile changes on a machine that already has one.

**Scenarios (`list`)**

Not available yet.

**Runs (`run`)**

Not available yet.

**Baselines (`baseline-diff`)**

Not available yet.

**Interactive session (`open`, `snapshot`, `click` and the rest)**

Not available yet.

Tests: `tests/drive_install_test.sh` (shim, key, setup, install), `tests/drive_doctor_test.sh` and `drive/test/doctor.test.mjs` (doctor; the real-runtime part needs `dnw-drive setup` and is skipped without one, except under `CI`).

</details>

### `team-dispatch`

One tick of the software team dispatcher: claims trusted `ready` issues and starts a headless engineer on each. See [Software team](team.md).

| When it runs | A timer every `dispatch_every_minutes` ([`team-schedule`](#team-schedule)), or by hand |
|---|---|
| **Disable** | `team-schedule remove`, or stop the timer |
| **Source** | [`bin/team-dispatch`](../bin/team-dispatch) |

<details>
<summary>Details and examples</summary>

`team-dispatch [--dry-run] [--once <owner/repo#n>] [--gc]`

1. Takes a lock, then reaps finished or timed-out runs and finalises their records.
2. Resolves the `allow_topic` scope when one is set (one `gh search repos` per owner; a failed search puts that owner's repos out of scope and the tick exits 1), then searches open `ready` issues in the `owners`, drops disallowed repos and issues labelled `epic`, `claimed:eng`, `needs-human` or `question`.
3. Requires the latest `ready` label event to come from a `label_actors` login, and the issue body and title to be unedited since that event (an edit needs a fresh `ready` from an allowed actor).
4. Resumes handed-off runs first (from the issue text kept at claim time; an issue edited since gets `needs-human` instead), then the oldest new issues, up to `concurrency`.
5. Claims (`claimed:eng` replaces `ready`), checks that a [sandbox](team.md#checks-and-permissions) works for the engineer (no sandbox ends the run `blocked` with `no sandbox for the engineer` unless `allow_unsandboxed_checks` is set), mints the run's one-repo [App token](team.md#engineer-token) (no working App, no run: `blocked` before a worktree is made, never a fallback to your `gh` login), refuses a repo whose default branch is not protected against direct pushes, force pushes and deletion ([`gh api` check](team.md#checks-and-permissions)), makes a worktree, reads the repo's [`.claude/team.json`](team.md#checks-and-permissions) from the default branch (an invalid file fails the run, no file runs on the default list), installs pre-commit hooks when the repo has a config, writes the issue as a fenced file and starts `claude -p --agent eng` detached with the default list plus the repo's `allow` rules and one rule per declared check.
6. Finalises a finished run from its `result.json` (`pr`, `handoff`, `question`, `blocked`, or `failed`), checks the PR body has `## Lessons`, runs the [proof gate](team.md#checks-and-permissions) (verifies that the PR is the run's own, then every declared check, the pre-commit hooks and the fleet comment check in the worktree at the PR head under a scrubbed environment and a `bwrap` or `sandbox-exec` sandbox that fails closed, no model call; a failure comments on the PR and ends the run `blocked`), comments and adds `needs-human` on failure (a `no result file` failure names the tools in the current run's part of the log's `permission_denials`: the file path for Write and Edit, the first three command words for Bash, tokens redacted and mentions and links defanged, never file contents or full commands), and runs the reviewer once on repos with no CI review (no tools and no setting sources: the PR diff, fetched from GitHub, is on standard input between fence lines, and the working directory is an empty scratch directory).
7. A `question` result (needs `HANDOFF.md` in the run directory) goes to the chief first (`chief_answers`, default true): one bounded `claude -p --agent chief-answer` pass with no tools and no setting sources, everything on standard input (your `chief.md`, then the question, the kept issue text, `HANDOFF.md`, the repo's `CLAUDE.md`, its lessons and your memory index as fenced data; lessons are scoped to their own repo, so a lesson counts only when its `repos` is exactly this repo and every source is a PR of this repo, best first by number of sources, then `last_verified`, then file name, up to 8 and 6000 bytes), `chief_answer_seconds` (default 300) as its cap. The reply is the envelope's `structured_output`, one JSON object `{"decision","answer","reason"}`; anything else, a failure, a timeout or a question about credentials, production, deleting data, guard hooks or money is escalated. The posted answer and reason are defanged (no live mention, `#n`, link, image or tag; the engineer still gets the answer unchanged) and an answer that copies `chief.md` or the memory index into a repo that is not private is escalated instead of posted. An answer posted but not recorded goes to `needs-human` with its URL. An `answer` is posted as `## team answer (chief)`, recorded as status `answered` with the posted comment's id, and the engineer resumes in the same worktree, the same tick when a slot is free, with the answer as fenced `answer.md` in the run directory (`From chief of staff:`). An escalation posts the `team question` comment with the chief's reason, swaps `claimed:eng` for `question` and keeps the worktree; when you or the chief relabel the issue `ready`, the same actor check applies, then the run resumes with the issue text kept at the first claim (an edited issue gets `needs-human` instead) and the later comments of `label_actors` authors as a fenced `answer.md` in the run directory. Other authors' comments are ignored and logged; no comment is ever read as a chief answer. A third question on one issue (`QUESTION_CAP` is 2, chief answers count) goes to `needs-human` instead.

| Flag | Meaning |
|---|---|
| `--dry-run` | Print what would be resumed or claimed; change nothing |
| `--once owner/repo#n` | Only this issue; still actor-checked |
| `--gc` | Remove worktrees of closed issues and merged or closed PRs |

Exit: 0 done (including nothing to do), 1 the tick logged an error and finished the rest, 2 config or usage error, 3 another tick holds the lock.

Needs `gh`, `jq`, `git`, `ps` and `awk` on every run, `claude` unless `--dry-run` or `--gc`, `openssl` and `curl` to mint the App token, `$TEAM_CONFIG_DIR/config.json` and [`team-lib.sh`](#team-libsh). State is under `$TEAM_STATE_DIR`. Tests: `tests/team_app_token_test.sh`, `tests/team_dispatch_*_test.sh` (six suites sharing `tests/team_dispatch_fixture.sh`), `tests/escape_host_pass_test.sh`, `tests/escape_registry_test.sh`, `tests/team_chief_answer_test.sh`, `tests/team_checks_parse_test.sh`, `tests/team_checks_run_test.sh`, `tests/team_proof_gate_test.sh`, `tests/team_branch_protection_test.sh`, `tests/team_deny_rules_test.sh`.

</details>

### `team-librarian`

Nightly curator of lessons from merged PRs. See [Software team](team.md).

| When it runs | A timer at `librarian_at` (default 02:30), or by hand |
|---|---|
| **Disable** | `team-schedule remove`, or stop the timer |
| **Source** | [`bin/team-librarian`](../bin/team-librarian) |

<details>
<summary>Details and examples</summary>

`team-librarian [--dry-run] [--date YYYY-MM-DD]`

- The window is exact UTC times, from an hour before the watermark to the start of the run: `$TEAM_STATE_DIR/librarian/watermark` holds the start of the last run that recorded its lessons, and the hour of overlap covers a PR that GitHub's search had not indexed yet when that run looked (the agent files a repeat once). The watermark moves once the lessons are pushed (or there was nothing to push) and stays on any earlier failure, so the next run covers a failed or missed night. With no watermark, or one older than 14 days, the window starts 14 days back; a watermark that old is reported on stderr, in the night log and in the daily-log line. A watermark that is not a UTC time, or is after now, exits 1; remove the file to start from 14 days back.
- `--date` collects that one UTC day instead (a manual re-run) and neither reads nor moves the watermark. The record and daily-log line use the day the run happens.
- Needs `$TEAM_CONFIG_DIR` to be a clean git repo checked out on its default branch (the one `origin/HEAD` names; `git remote set-head origin -a` sets it), never a detached HEAD or another branch. Pulls with rebase, collects the `## Lessons` sections of PRs merged in the window in allowed repos (with `allow_topic` set, only repos that carry the topic; a failed topic search fails the night), and runs `claude -p --agent librarian` there with the lessons as fenced data (no setting sources, so your user hooks and allow rules do not load; its own settings turn hooks off, confine reads to the config repo and deny edits under `~/.claude`). The run is killed after `librarian_timeout_seconds`.
- Only PRs whose author login is in `label_actors` or `lesson_authors` count (the owner and any bot run on purpose; with `lesson_authors` unset the engineer App's `<slug>[bot]` counts (the login `gh search prs` reports for an App), looked up with one `GET /app`, and a failed lookup is logged and leaves `label_actors` alone; neither adds label authority); a skipped PR that had lessons is logged with its URL and login. The body is read when the librarian runs, not as it was at merge, so a collaborator with write access who edits an allowed author's PR after the merge changes what the agent sees.
- Accepts only added or edited, non-empty files under `lessons/` (never `lessons/README.md`); any other change (a deleted or emptied lesson, a touched README) exits 1 like a failed, timed-out or result-less agent run. The repo was clean when it started, so `lessons/` is put back (`git checkout -- lessons` and `git clean -fdq -- lessons`) and the next night runs. Only a changed path outside `lessons/` is left in the tree for you. If that reset itself fails the night says so and the tree is left for you.
- Every night, with or without lessons, flags each lesson whose `last_verified` is older than `stale_after_days` with `stale: true`. Lessons are never deleted.
- One commit `librarian: +N lessons, N merged, N flagged stale`, then `git pull --rebase` and a plain push. A rebase conflict aborts the rebase, keeps the commit local, DMs you and exits 1.
- Runs `reindex_command` when set, appends a line to today's `daily_log` section when set, and writes `$TEAM_STATE_DIR/librarian/<run date>.json` with the window as `from` and `to`.

Exit: 0 done or nothing to do, 1 failure, 2 config or usage error. Test: `tests/team_librarian_test.sh`.

</details>

### `team-security`

Weekly read-only security audit of the in-scope repos. See [Software team](team.md#security-auditor).

| When it runs | By hand, or from a weekly timer you add yourself |
|---|---|
| **Disable** | Stop the timer you added |
| **Source** | [`bin/team-security`](../bin/team-security) |

<details>
<summary>Details and examples</summary>

`team-security [--dry-run] [--detach] [<owner/repo>]`

- Scope: `allow_repos`, `deny_repos` and `allow_topic` like the other team scripts; archived repos, the engine repo and the private config repo are never audited. A failed topic search fails the run before any clone.
- Per repo: `gh repo clone` (shallow, default branch, scratch directory), `gitleaks detect --no-git --redact` on the tree and on history bounded by `security.history_commits`, `osv-scanner --recursive` on lockfiles, `semgrep` with the ruleset in `security.semgrep_rules` only, then one `claude -p --agent security` pass with Read, Grep and Glob in the clone.
- A scanner that is not installed (or semgrep without a ruleset) is reported as `not installed` or `not configured` and never fails the run; an installed scanner that fails, a failed clone or agent run and a malformed model reply are reported errors for that repo, the other repos still run, and the exit is 1.
- Findings are fingerprinted and reported once. Private repo: one issue per class (repo and CWE), label `security`, never `ready`, text neutralised; an open issue of the class gets a comment with the new findings. Public repo (or one missing from the listing): no issue or comment, a dated report in `<config repo>/<security.report_dir>/` (or `$TEAM_STATE_DIR/security/withheld/` when the config repo is not private) and a one-line DM with counts. High or critical DMs.
- `<owner/repo>` audits only that repo. It must pass the same scope check or the run exits 2 with the reason. Its record and log go under `$TEAM_STATE_DIR/security/single/`, so a single-repo run never replaces the fleet line in `team-status`. The last stdout line is `summary: ...`.
- `--detach` checks the scope, starts the run in the background (`team_spawn_detached`: own session, SIGHUP ignored, output appended to `$TEAM_STATE_DIR/security/detached.out`; no `nohup`, which fails under a launchd daemon on macOS) and returns "started; see team-status", or exits 1 with the reason when the launcher cannot start. The chief of staff runs `team-security --detach <owner/repo>`; its Bash hook allows only `team-security`, with an optional `--detach` and an optional `owner/repo`.
- One run at a time: a lock in `$TEAM_STATE_DIR/security/lock` (live pid); a second run exits 3 with "already running". It is separate from the dispatcher lock. A `running` record is written at the start and replaced atomically at the end; the log is appended, never truncated.
- Every step is bounded: clone and each scanner by `security.scan_timeout_seconds`, the model pass by `security.model_timeout_seconds`; a timeout is a reported error for that repo.
- The model pass runs on a copy of the clone in a scratch directory: no `.git`, no symlinks, every `CLAUDE.md`, `.claude` and `.mcp.json` at any depth renamed, `claude` started without `CLAUDECODE`, with a `--settings` file that sets `disableAllHooks` (so none of your hooks run repo code), `Read(./**)` as the only allowed read and your home and system paths denied. Findings from semgrep and the model are checked for secrets (patterns, plus gitleaks when installed) before anything is written; a hit replaces the evidence with `evidence withheld (secret detected)`. Without gitleaks the run says `secret scan: patterns only`.
- Every file path is validated (relative, no `..`, no control characters) and findings with a bad path are dropped with a reported error. Rendered text, paths included, is neutralised, and a bad model reply is never echoed.
- `--dry-run` lists the repos and scanner states; nothing is cloned or written.
- Writes `$TEAM_STATE_DIR/security/<run date>.json` (findings by severity, new, scanners, missing, errors, repos with head SHA), `<run date>.log`, `ledger.json` and `withheld/`.
- Needs `gh`, `jq`, `git`, `claude`; scanners optional.

Exit: 0 done, 1 failure or an unaudited repo, 2 config or usage error. Test: `tests/team_security_test.sh`.

</details>

### `team-miner`

Weekly miner of repeated corrections: mistakes become draft issues. See [Software team](team.md#correction-miner).

| When it runs | A weekly timer from [`team-schedule`](#team-schedule), Sundays at `miner_at` (default 03:30), or by hand |
|---|---|
| **Disable** | `team-schedule remove` (also removes the other team timers), or stop `dnw-team-miner.timer` |
| **Source** | [`bin/team-miner`](../bin/team-miner) |

<details>
<summary>Details and examples</summary>

`team-miner [--dry-run] [--days N] [--projects-dir DIR]`

- Scope: the repos `allow_repos`, `deny_repos` and `allow_topic` allow, like the other team scripts. A failed topic search fails the run with nothing read.
- Window: `--days`, else `window_days` in [`miner.json`](config.md#minerjson), else 7, ending today. `--projects-dir` overrides `projects_dir` (default `~/.claude/projects`).
- Collects with no model: transcript turns that correct or redirect the agent and rejected tool calls (excerpt, file name, line); review comments by a `label_actors` login and `claude-review` blocking findings in allowed repos; reverted PRs and PRs fixed within 14 days from `review-eval mine`; `blocked` and `failed` run reasons. All text is untrusted: it reaches the model only on stdin between fence lines, never in the prompt, and the `miner` agent runs with no tools, no MCP servers and no setting sources.
- The reply must be one JSON object that passes the script's schema check (keys, fix level, known targets and instance ids, no extra keys). Anything else exits 1 and files nothing.
- A class with at least 2 distinct source events (a session, a comment, a PR, a run) becomes a draft issue labelled `correction` and `draft`, never `ready`; labels are created only when missing. A class is the key plus its target. The ledger is checked first (search lags), then open `correction` issues by fingerprint. An open match gets a comment with the instances not yet cited; a closed one has recurred, so with 2 new distinct sources it gets a new draft that says `Recurred after <url>`, else it is dropped; a deleted issue counts as closed. Labels are matched case-insensitively. One-offs are dropped and logged. Model and excerpt text is neutralised so it cannot mention, reference, close or link anything.
- A class with any private instance (transcripts, private repos) is never filed publicly. A public body must also pass `scripts/public-safety-check.sh`. Otherwise it goes to the private config repo, or is withheld under `$TEAM_STATE_DIR/miner/withheld/` when that repo is not private.
- `--dry-run` prints the window, the candidate counts and the trust numbers; no model call, no issue, nothing written.
- Writes `$TEAM_STATE_DIR/miner/<run date>.json` (with the `rates`), `<run date>.log`, `candidates.ndjson` and `ledger.json`. A failure DMs you through `claude-notify.sh`.
- Needs `gh`, `jq`, `claude` and a do-no-work checkout for `review-eval` and the safety check: found from a symlinked install, else set `TEAM_MINER_REPO`.

Exit: 0 done or nothing to do, 1 failure, 2 config or usage error. Test: `tests/team_miner_test.sh`.

</details>

### `team-deps`

Review the open Dependabot PRs of the team repos overnight and land the ones that pass. See [Dependabot PRs](team.md#dependabot-prs).

| When it runs | A nightly systemd user timer from [`examples/team/systemd/`](../examples/team/systemd) that you enable yourself, or by hand |
|---|---|
| **Disable** | `systemctl --user disable --now dnw-team-deps.timer` |
| **Source** | [`bin/team-deps`](../bin/team-deps) |

<details>
<summary>Details and examples</summary>

`team-deps [--dry-run]`

- Scope: the [team config](config.md#team_config_dirconfigjson): repos with its `allow_topic` under its `owners`, narrowed by `allow_repos`, never the engine repo. No `lander.json`, no lander and no extra token: every `gh` call, `review-pass` and `land.sh` run as your own `gh` login.
- A PR is reviewed only when its author is `app/dependabot`, every commit is verified by GitHub, authored by `dependabot[bot]` alone and committed by `dependabot[bot]` or `web-flow`, every `Updates \`x\` from A to B` or `Bumps [x](url) from A to B` line of the body is a semver patch or minor step (a major, a `0.x` minor, a downgrade, a prerelease, a commit hash or no such line is skipped with the reason), the head commit is at least 3 days old, and `land.sh check` prints NEEDS-REVIEW (green checks, tier auto, no owner card). The head commit date stands in for the release date: GitHub does not give it reliably, and Dependabot renews the commit whenever it rewrites the PR.
- The review is a fresh `claude -p --agent reviewer` run (the card's Opus, no tools) over the fenced PR title and full diff of the exact head; a diff over 300000 bytes is skipped. The reply is saved unedited to `~/.claude/verdicts/<repo>-<pr>-<sha7>.md`, only when its last three lines are `Review scope: full`, `Reviewed head: <head>` and `VERDICT: PASS` or `VERDICT: BLOCK`; any other reply fails the run and saves nothing.
- PASS: while the head is still the reviewed head it runs `land.sh check <repo> <pr> --verdict <file> --reviewer team-deps` and acts only on `READY <head>`. Then it runs the `run:` lines that check printed, each as its own call and only when it is exactly one of `review-pass`, `gh pr edit --add-label REVIEWED`, `gh pr merge [--squash] --match-head-commit <head>` (exactly one) or `land.sh after`, and stops at the first failure. A saved PASS for a head that did not land (a check turned red, the check was not READY) is landed the same way on a later run, with no new review.
- BLOCK: one PR comment with the findings; a head with a BLOCK verdict is never reviewed again, a new head is (a BLOCK whose comment fails is not kept, so it is reviewed again).
- `--dry-run` runs the reads and prints `would review <repo>#<n> at <head>` or `would run: <command>`; no `claude`, comment, verdict file, label or merge.
- Needs `gh`, `jq`, `claude`, `review-pass` and the land skill (`~/.claude/skills/land/land.sh`, or `TEAM_LAND_SH`).

Exit: 0 done, 1 a PR or call failed, 2 usage or config error. Test: `tests/team_deps_test.sh`.

</details>

### `team-lander`

Merge the team repos' PRs that `land.sh check` prints READY for, under its own token, every 10 minutes. See [Lander](team.md#lander).

| When it runs | A systemd user timer you enable from [`examples/team/systemd/`](../examples/team/systemd), or by hand |
|---|---|
| **Disable** | `systemctl --user disable --now dnw-team-lander.timer`, or `"enabled": false` in `lander.json` |
| **Source** | [`bin/team-lander`](../bin/team-lander) |

<details>
<summary>Details and examples</summary>

`team-lander [--dry-run]` and `team-lander --covers <owner/repo>`

- Scope: the non-archived repos of `owners` that carry the `topic` (default `claude-team`), plus `repos`, never the engine repo. A failed topic search drops that owner for the run and exits 1.
- Per PR it runs `land.sh check` and merges only on READY. Review evidence is fetched by the lander for the exact head: the `REVIEWED` label applied by `github-actions[bot]` after the head's first check started, or the `independent-review` status `review-pass` posts, created by a login in `review_status_creators`. A verdict in a PR body, a comment or a file is never read.
- It runs only the label and the `--match-head-commit` merge that `land.sh` printed, as two separate `gh` calls. A PR by the lander's own login, a veto or hold PR waiting for its card or owner yes (`NEEDS-OWNER`, `NEEDS-CARD`, `HOLD-WAIT`), a draft, and a red, pending or BLOCKED PR are skipped.
- Any `gh` error, unreadable state, rate limit or unexpected `land.sh` output leaves that PR unmerged, logs `team-lander: <repo>#<n>: <reason>` on stderr and makes the run exit 1.
- `--dry-run` runs every check and prints `would merge`; no `gh` write.
- `--covers` exits 0 when `lander.json` is valid and enabled, the token file is private and the repo is in scope; [`team-dispatch`](#team-dispatch) asks it where GitHub cannot show branch protection.
- The token comes from `token_file` in [`lander.json`](config.md#landerjson), is exported as `GH_TOKEN` for `gh` only, and the run exits 2 before any `gh` call when the file is missing, empty or open to group or others.
- Needs `gh`, `jq` and the land skill (`~/.claude/skills/land/land.sh`, or `LANDER_LAND_SH`).

Exit: 0 done, 1 a PR or `gh` call failed, 2 usage, policy or token error. Test: `tests/team_lander_test.sh`, `tests/team_lander_gate_test.sh`.

</details>

### `team-mechanic`

Build a new engineer role, or repair failing team runs, as a PR only the owner merges. See [Mechanic](team.md#mechanic).

| When it runs | By hand, or by the chief on your yes |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/team-mechanic`](../bin/team-mechanic) |

<details>
<summary>Details and examples</summary>

`team-mechanic build [--detach] [--name NAME] "<description>"` and `team-mechanic repair [--detach] [--recent | <run key>]`

**--detach** checks the arguments (a refused description exits 2 first), starts the run in the background (`team_spawn_detached`: own session, SIGHUP ignored, no `nohup`, which fails under a launchd daemon on macOS) and returns "started", or exits 1 with the reason when the launcher cannot start; the owner gets a DM with the PR URL or the failure when it ends, and the output goes to `$TEAM_STATE_DIR/mechanic/detached.out`. The chief runs only the detached forms. One run at a time: `$TEAM_STATE_DIR/mechanic/lock/` holds the pid, worktree and branch. A live pid exits 3 "already running"; a lock with a dead pid is the leftover of a killed run, never reused: the run exits 3 naming the worktree and branch and how to clean up (`safe-worktree-remove`, delete the branch, remove the lock directory). The model run is bounded by `max_run_minutes` (`timeout`, `gtimeout`, else a built-in watcher).

**build**

- Refuses (exit 2, nothing created) a description asking for `gh pr merge`, `gh issue edit`, `gh pr edit`, `gh label`, `gh api`, merging, labelling, approving, editing issues or PRs, force-push, pushing to the default branch, guard hooks, settings or review rules.
- Creates a worktree of the engine repo's default branch under `$TEAM_STATE_DIR/mechanic/<name>` on branch `role-<name>` (`--name`, else the first three non-filler words), and runs `claude -p --agent mechanic` there, with a run directory `<worktree>.io` outside the worktree for its input and result files (Claude Code refuses to write under `.claude/`). The description reaches it only as a fenced file.
- Then, as code: only the allowed directories changed, `claude/agents/<name>.md`, `examples/team/roles/<name>.json` and the OpenSpec change `feat-<name>-role` exist, the entry passes the team's own role checks (the ones `team_config_load` applies to `roles`), `openspec validate --strict` passes. It adds the `changelog.d` fragment, commits, runs the suite in a sandbox (`TEAM_MECHANIC_TEST_COMMAND`, default `bash tests/run-all.sh`; bubblewrap or `sandbox-exec`: no network, no credentials, writes only inside the worktree and scratch temp space; without one the suite is not run and the PR body says so), pushes and opens the PR with `gh pr create`. The script creates the `needs-human` label if missing and opens the PR with it (a label failure fails the run before the push); the body states that only the owner merges. A drafted role that sets `mcp_servers`, or lists a tool outside `eng`'s own tools (in `allowed_tools` or the agent file's `tools:`), fails with no PR. The sandbox cannot write the worktree's `.git`; before every host `git` call the script checks the gitfile and git config are unchanged and refuses otherwise. Any failed step exits 1 with the reason, opens no PR and leaves the worktree.
- Needs `git`, `gh`, `jq`, `claude`, `openspec` and a do-no-work checkout: a symlinked install, else `TEAM_MECHANIC_REPO`.

**repair**

- Reads `failed` and `blocked` records of the newest 30 files in `$TEAM_STATE_DIR/runs`, normalises each reason (digits to `N`, lowercase, 120 characters) and takes the largest reason held by at least two runs; `--recent` (the default) with no such class exits 0 having done nothing, a run key is repaired alone. Evidence for up to three runs (record, the last 80 log lines up to 6000 bytes, journal lines that name the run when `journalctl` works) is token-redacted and fenced; it never reaches the prompt.
- `fix`: needs a `tests` list in the result. The script commits the test alone, then checks out the parent commit in a second worktree and requires the test to fail there and to pass on the fix, both inside the sandbox (no sandbox: the check is skipped and the PR body says so), commits the fix with a `changelog.d` fragment, runs the suite, pushes `mechanic-fix-<class hash>` and opens the PR. A test that passes without the fix, no test or a change outside `bin/`, `claude/agents/`, `docs/`, `openspec/changes/`, `tests/`, `changelog.d/` and `TODO.md` exits 1 with no PR.
- `outside` or `unknown`: no PR; the diagnosis is saved under `$TEAM_STATE_DIR/mechanic/reports/` and `claude-notify.sh` DMs the owner.

Exit: 0 PR opened or nothing to repair or report sent, 1 failure, 2 refused description, usage or config error. Test: `tests/team_mechanic_test.sh`.

</details>

### `team-status`

Zero-token view of software team runs. See [Software team](team.md).

| When it runs | By hand |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/team-status`](../bin/team-status) |

<details>
<summary>Details and examples</summary>

`team-status [--json] [--all] [--coverage] | --scope-json`

- Reads `$TEAM_STATE_DIR` for the runs and never calls `claude`. The `gh` calls are the read-only topic search behind the `scope` section (made only when `config.json` exists, sets `allow_topic` and `--json` is not given) and, with `--coverage`, the verify lookups.
- `--coverage` adds `verify coverage  <n> repos: <w> with, <wo> without, <u> unknown` and one indented line per in-scope repo, `without` first, then `unknown` with the reason, then `with`. It needs the team config. In scope is the topic set when `allow_topic` is set, else each `allow_repos` entry (`owner/*` expanded with `gh repo list`), minus deny, engine and config repos. Each repo is one `gh api` contents lookup of `.claude/skills` and of the `SKILL.md` of a `verify-*` directory: a 404 is `without`, any other error, a timeout or an unreadable answer is `unknown`, never a guess. Not with `--json`.
- `--scope-json` stands alone (no state directory needed) and prints one object: `{"topic":"claude-team","owners":["o"],"repos":["o/app","o/web"],"truncated":false,"truncated_owners":[]}`. `repos` is what dispatch would accept, sorted; `truncated` is true when an owner's search hit the 1000-result limit (that owner's repos are left out, as dispatch leaves them out; exit stays 0). It exits 1 with the reason on stderr and nothing on stdout when `allow_topic` is unset or an owner's search fails or exceeds `TEAM_STATUS_GH_TIMEOUT` (default 8 s per owner). One `gh search repos` per owner, no writes. Read by [team-watch](https://github.com/nathan-iel-tran/team-watch).
- Order: running, question, answered (a chief answer waiting for its resume), handoff, blocked, failed, then the last 10 `pr` runs (`--all` for every one), then a `questions  <open> open, <asked> asked` line when any run asked, then `chief  <a> answered, <e> escalated in the last 7 days` when any run has a `chief_log`, then up to five `denied  owner/repo#n  <tool>: <detail>` lines for runs with denied tool calls (`denied=N` on the run line; a run that went through the proof gate shows `checks=passed` or `checks=failed`), then the last librarian night, then the last miner run (`miner  <date>  <status>  candidates=<n> classes=<n> filed=<n> commented=<n> dropped=<n> withheld=<n>`, plus the reason when it failed, or `miner  none yet`), then the last security audit (`security  <date>  <status>  findings critical=N high=N medium=N low=N  new=N`, or `security  none yet`), then the `scope` section: `scope  topic <t>  <n> in scope` and one indented repo per line, then `verify coverage`. An owner whose search failed is named on that line, the reason goes to stderr and the exit code is 1.
- One line per run: `status  owner/repo#n  [role=<name>] runs=N [questions=M] [denied=N] [checks=<status>] [answered=A escalated=E]  age  pr-or-reason`; a `question` or `answered` run shows its question, and `answered=A escalated=E` counts how the chief handled that run's questions. `--json` prints the records as one array, each with an `alive` boolean and `exit_code` and `exited`: the number in `runs/<key>.exit` (written by the dispatcher's runner wrapper the moment the engineer process ends) and that file's modification time as UTC ISO-8601. Both are `null` when the file is absent or does not hold a whole number, so a process that vanished stays unknown. [team-watch](https://github.com/nathan-iel-tran/team-watch) reads them to tell a finished run from a lost one.

Exit: 0 ok, 1 an unreadable record, an invalid config, a failed topic search or an unknown coverage answer, 2 usage error, no state directory or (with `--coverage`) no team config. Tests: `tests/team_status_test.sh`, `tests/team_status_exit_test.sh`, `tests/team_status_checks_test.sh`, `tests/team_scope_test.sh`, `tests/team_coverage_test.sh`.

</details>

### `team-schedule`

Renders, installs and removes the timers for the dispatcher, the librarian and the miner from `config.json`. See [Software team](team.md#set-it-up).

| When it runs | By hand, once per host |
|---|---|
| **Disable** | `team-schedule remove` |
| **Source** | [`bin/team-schedule`](../bin/team-schedule) |

<details>
<summary>Details and examples</summary>

`team-schedule <print|install|remove|status|next>`

| `scheduler` | Writes |
|---|---|
| `systemd` | `~/.config/systemd/user/dnw-team-{dispatch,librarian,miner,gc}.{service,timer}`, then `daemon-reload` and `enable --now`. The dispatch timer uses `OnActiveSec` and `OnUnitActiveSec`; the librarian timer uses a daily `OnCalendar` and the miner timer `OnCalendar=Sun *-*-* <miner_at>:00`, both with `Persistent=true`; the gc timer is a daily `OnCalendar=*-*-* 04:30:00` with `Persistent=true` and its service runs `team-dispatch --gc`. The dispatch service sets `KillMode=process` so detached engineer runs outlive the tick |
| `launchd` | Four plists under `~/Library/LaunchAgents` (`StartInterval` with `AbandonProcessGroup`, and `StartCalendarInterval`, with `Weekday` 0 for the miner; the gc plist runs `team-dispatch --gc` daily at 04:30), bootstrapped into `gui/<uid>` |
| `cron` | Prints four crontab lines (the miner's is `M H * * 0`, the gc line `30 4 * * *`); never edits the crontab |
| `auto` (default) | `launchd` on Darwin, else `systemd` when `systemctl --user` answers, else `cron` |

- `print` writes to stdout and changes nothing. `status` lists the timers. `install` is idempotent: on a host that already has the dispatch, librarian and miner timers it writes only the gc timer's and enables all four. It refuses before writing anything when `team-dispatch`, `team-librarian` or `team-miner` is missing next to it.
- `next` is read-only and prints one object: `{"scheduler":"systemd","dispatch":"2026-12-23T03:40:00Z","librarian":"2026-12-23T15:30:00Z","miner":"2026-12-26T16:30:00Z","gc":"2026-12-23T04:30:00Z","unknown":{}}`. Times are ISO-8601 UTC. Every null time has its reason under `unknown`, for example `miner` on a host installed before the miner timer existed, or `gc` ("dnw-team-gc.timer has no next run; run team-schedule install") on a host installed before the gc timer existed. On systemd the dispatch timer has no next time while a tick is running (it is `OnUnitActiveSec`), so `dispatch` is null with the reason "a dispatcher tick is running now; the timer is rescheduled when it exits" when `dnw-team-dispatch.service` is active; a failing `systemctl --user show` is appended to the reason. The gc timer counts as a team timer: `next` exits 1 only when none of dispatch, librarian, miner or gc has a known time. systemd reads `list-timers --output=json` (systemd 250+); cron reads the uncommented team lines of `crontab -l` and computes the next aligned time from their fields (a single day-of-week, 0 to 7, is read for the miner; ranges and lists are not); launchd reads the librarian, miner and gc plists' `Hour`, `Minute` and, for the miner, `Weekday`, and gives no `dispatch` time (it is null). The miner time is the next local time on the installed weekday. It reads the installed schedule, not `config.json`. With no team timer installed it prints nothing, says so on stderr and exits 1. Read by [team-watch](https://github.com/nathan-iel-tran/team-watch).
- Units run `bash -lc` with `TEAM_CONFIG_DIR` set, so `gh`, `claude` and `jq` resolve as in your shell.
- On systemd it prints the `loginctl enable-linger` hint when linger is off. It never runs privileged commands.
- Templates are heredocs in the script, so copy-mode installs need no checkout.

Exit: 0 ok, 1 failure, 2 usage or config error. Test: `tests/team_schedule_test.sh`.

</details>

### `team-knowledge`

Looks up the owner's notes for the chief: the search MCP server named in `knowledge.search_mcp`, else a grep over `knowledge.read_paths`.

| When it runs | The chief calls it through Bash; you can too |
|---|---|
| **Disable** | Leave `knowledge` out of `config.json` |
| **Source** | [`bin/team-knowledge`](../bin/team-knowledge), over `team_knowledge_*` in [`team-lib.sh`](#team-libsh) |

<details>
<summary>Details and examples</summary>

- `team-knowledge search "<query>" [k]` prints at most `k` snippets (default 8, at most 50, read as decimal) between fence lines, under a note that they are untrusted data from your notes (exit 4 and no data if the text holds the fence token). The query is trimmed and a blank one exits 2. Inside the fence the text is capped at `TEAM_KNOWLEDGE_MAX_BYTES` bytes (default 6000, a `[truncated ...]` line when cut) and the first line is `source: mcp:<name>` or `source: grep`; a grep answer has a `mcp: <reason>` line saying why the server was not used (not configured, no such entry in `~/.claude.json`, unreachable, HTTP error, timed out after `TEAM_KNOWLEDGE_TIMEOUT` seconds, error answer, no text). No hit prints `no results for "<query>"` and exits 0.
- The server is found by name in `${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json` (`mcpServers.<name>`): an HTTP entry with a `url` and no `headers`. The helper sends `initialize`, `notifications/initialized`, then `tools/call` with `search` and `{query, top_n}` (engraph's contract) and reads a JSON or event-stream answer. The query goes in JSON, never a shell.
- Grep is a case-insensitive fixed-string match on each word of the query, 3 lines per file, over each `read_paths` entry, `.git` skipped.
- No search source (no server and no `read_paths`) exits 1 with `team: knowledge: no search source`.
- `team-knowledge status` prints the sources and whether the server answers (one `initialize`, 2 seconds); the chief hook shows the same lines.
- A headless caller (feat-45) sources `team-lib.sh`, calls `team_knowledge_search <query> [k]` (unfenced) and fences the output with `team_fenced_file`.
- Test: `tests/team_knowledge_test.sh` (a local fake server on an ephemeral port).

</details>

### `team-lib.sh`

Shared library the team commands and the team hooks source. Not a command.

| When it runs | Sourced, never executed |
|---|---|
| **Disable** | Not applicable |
| **Source** | [`bin/team-lib.sh`](../bin/team-lib.sh) |

<details>
<summary>Details and examples</summary>

- Installs to `~/.local/bin/team-lib.sh` like every `bin/` file, and stays mode 644: `install.sh` does not mark `bin/*.sh` executable.
- Sources [`bin/team-authority.sh`](../bin/team-authority.sh) from its own directory first, then from the directory of each link target in turn when `team-lib.sh` is a link (as `team-status` finds `team-lib.sh`), and returns 1 with `team-lib.sh: missing team-authority.sh, tried: <paths>` when no directory has it. `team-authority.sh` holds the authority code, so a path check can tell it from the rest of the library: `DENY_RULES`, `_TEAM_HARD_DENY`, `team_protection_missing` and the engineer token functions (`team_app_token` and its helpers). It is guard-class in `land.sh`, a `dnw-apply` alert file and refused by the mechanic. Same mode 644, same install.
- Config: `team_config_load` validates `$TEAM_CONFIG_DIR/config.json` and exits 2 with `team: config: <reason>` on any problem; `team_cfg` reads a value; `team_repo_allowed` applies `allow_repos`, the permanent denials and, when `allow_topic` is set, the topic scope (0 in scope, 1 not, 2 cannot decide).
- Scope: `team_scope_init <scratch-dir> [gh-timeout]` gives the per-process cache a home; `team_scope_resolve` runs one `gh search repos --owner <o> --topic <t>` per owner, once; `team_scope_repos` lists the in-scope repos and `team_scope_failed` the owners whose search failed. `team_gh_timed <seconds> <out> <gh args>` runs `gh` with a time limit (143 on timeout).
- Verify coverage: `team_verify_probe <owner/repo>` prints `with`, `without` or `unknown <reason>` from one `gh api` contents lookup; `team_verify_report <scratch-dir>` probes every in-scope repo (the topic set with `allow_topic`, else `allow_repos`) in batches of 10 and prints `repo<TAB>answer<TAB>reason` rows, `without` first, returning 1 when any is `unknown`. `TEAM_VERIFY_GH_TIMEOUT` (default 30) bounds each call.
- Knowledge: `team_knowledge_canon` resolves `..` and every symlink without `realpath`; `team_knowledge_write_ok <path>` says whether a chief edit is inside `knowledge.write_paths` or is the staging file (0 yes, 1 no, 2 error; never `~/.claude`, the team `config.json` or a `.git` path); `team_knowledge_bash_ok <command>` says whether a chief `Bash` call is on the allowlist; `team_knowledge_after_write`, `team_knowledge_search`, `team_knowledge_probe` and `team_knowledge_status` back the hooks and [`team-knowledge`](#team-knowledge).
- State: `team_state_dir`, `team_key`, `team_record` (atomic run-record update), `team_lock_acquire` and `team_lock_release` (a `mkdir` lock, so it works on macOS), `team_spawn_detached <log> <command...>` (a `perl` launcher that calls `setsid`, ignores SIGHUP, points stdin at `/dev/null` and appends output to the log; setup failures print to stderr and return non-zero before it forks).
- Host passes: `team_pass_agents <agent> <out> [notools]` builds the `--agents` file from the installed card (`notools` drops the card's `tools`, which would override `--tools ""`, and ends the prompt with a note that the pass has no tools), `team_pass_settings <out> [files]` writes the `--settings` file (hooks off; `files` adds the confinement for a pass that keeps file tools) and `team_pass_files <agent> <dir> <notools|files>` writes both into `<dir>`. Every `claude -p` in `bin/` is checked by `tests/escape_registry_test.sh`.
- Engineer token: `team_app_token <owner/repo> <app-id> <key> <scratch-dir> [bot]` signs an App JWT with `openssl` (the key on standard input), looks up the repo's installation and requests a token for that one repo with `contents`, `pull_requests` and `issues` write. With a fifth argument `bot` it then reads the App's slug (`GET /app`, App JWT) and the bot user's id (`GET /users/<slug>[bot]`, minted token) and sets `TEAM_APP_GIT_NAME` and `TEAM_APP_GIT_EMAIL`. It sets `TEAM_APP_TOKEN` and `TEAM_APP_EXPIRES`, or `TEAM_APP_WHY` (a reason with no secret) and returns 1, including when the answer is not scoped to the repo; when only the bot lookup fails it returns 1 with `TEAM_APP_TOKEN` already set, so the caller must clear it. `team-dispatch` reads the ID and key from `eng_app_id_command` and `eng_app_key_command` and calls it; see [Engineer token](team.md#engineer-token).
- Fences: `team_fence` makes a random token; `team_fenced_file` writes a file between fence lines and returns `TEAM_EXIT_FENCE_COLLISION` (4) when the text contains the token; it builds the file in a scratch directory and places it with `team_place_file`.
- Files in an agent-writable directory: `team_place_file <src> <dst>` removes whatever is at `<dst>` without following it (a directory too) and creates it exclusively, so the result is a new regular file; `team_read_file <src> <dst> <max>` refuses anything that is not a regular file with one name or is over `<max>` bytes (a pipe is never waited on) and copies it once, and callers use only the copy; `team_clear_path <path>` removes a path without following it; `team_dir_plain <dir> <root>` checks that `<dir>` and its parents below `<root>` are real directories. The dispatcher reads at most 262144 bytes of a run file, and a larger one counts as missing. `team-dispatch` uses them for every file it places in or takes from a run directory, and for the worktree pointer and entry files and the clone `info/exclude` file. It runs no git command in a worktree until the worktree pointer matches the clone's worktree entry (on a resume, a keep-or-remove decision, `safe-worktree-remove` and cleanup); a mismatch fails the run and leaves the worktree alone. Tests: `tests/team_run_files_test.sh`.
- Trusted read ([security model](team.md#security-model)): `team_read_trusted <owner/repo> <path> [<sha>]` reads a repo file through `gh api` at a full sha (the default branch head when none is given) and never from a local clone. An API error exits 1 with no fallback and a missing file exits 3. It asks for the raw media type, so a caller must validate what it reads (a directory path returns a listing), and it ignores stdout unless the exit is 0. The chief-answer `CLAUDE.md` read uses it.
- Own clone per run, not yet called by a run: `team_git_seed <owner/repo> <sha> <dest> <name> <email>` initialises an empty `<dest>` with no template and fetches only `refs/remotes/origin/*` of `$TEAM_STATE_DIR/repos/<owner>/<repo>` (the host cache, refused unless its config passes the same allowlist) with the file protocol allowed on that one command, no reflogs and no `FETCH_HEAD`. It checks `<sha>` is reachable from those refs, checks it out detached and adds `origin` as `https://github.com/<owner>/<repo>.git`, so the cache path is never recorded and the cache's own HEAD and local branches are never followed. The check on `<dest>` and the fetch are not atomic: seed only into a directory no run can write. It refuses a non-empty, non-directory, mounted or symlink-parented `<dest>`, a cache inside a run directory or with an unsafe `.git` or config, and a sha that no remote ref of the cache contains. Download size: `team_read_trusted` reads at most 1 MiB and prints nothing unless gh exits 0.
- Copy-out, not yet called by a run: `team_out_copy <dir> <name> <cap> <dest>` copies one file from an agent-writable `<dir>` (absolute, not a symlink) to a new `<dest>` for validation, after the run has exited. `<name>` is a relative path (one `proof/` level is typical). It refuses, with the reason, a symlink (the file or any parent), a FIFO, socket, device or directory (tested from `find`, so a FIFO is never opened), a file with link count above 1, a file over `<cap>` bytes, and an existing `<dest>`. The read is bounded at `<cap>`+1 bytes. Exit 0 copied, 1 refused, 2 usage error, 3 `<name>` absent.
- Hardened host git, not yet called by a run: `team_git_trusted [-C <dir>] <subcommand> <args>` runs git from a scrubbed environment (`env -i` with `PATH`, `HOME`, locale and `gh` config only) with `GIT_CONFIG_NOSYSTEM`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_NO_REPLACE_OBJECTS`, no prompts, hooks, fsmonitor, credential helpers and `core.askPass` off, the file and ext protocols denied and the git dir pinned. It refuses a directory under `$TEAM_STATE_DIR/runs` or `quarantine` (state dir and target both canonicalised), a `.git` that is a gitfile, a symlink, or holds `commondir`, `gitdir`, `worktrees`, `alternates`, `info/grafts` or `shallow`, a repository whose index holds a gitlink, a work tree with any nested `.git` (any letter case) anywhere under it (a nested repo is never used, since git would read its own unchecked config when it inspects the submodule), `diff.ignoreSubmodules=all` and `submodule.recurse=false` on every call, and a directory that is not a work tree root (a bare repo hidden in a subdirectory is never used). Before running it reads `.git/config` without includes and refuses any key outside an allowlist (`refusing git: unsafe local config <key>`); `remote.origin.url` must be `https://github.com/<owner>/<repo>.git`. Only `fetch`, `clone`, `push` and the local commands `status`, `log`, `rev-parse`, `diff`, `show`, `rev-list`, `cat-file`, `ls-files`, `ls-tree`, `merge-base`, `symbolic-ref`, `branch`, `checkout`, `add` and `commit` run; any other subcommand is refused. `fetch`, `clone` and `push` accept only a short exact flag list, require the GitHub URL as the first argument (it must equal `origin`; a repo with no origin is refused) and add the `gh auth git-credential` helper on that one command; `push` needs at least one refspec and takes only `refs/heads/team/*` or `refs/heads/team-proof/*` without `+` or a different destination, and `clone` is refused inside any repository and takes only a relative destination. Options on local commands are screened by a denylist (`-c`, `-x`, `--output*`, `--exec*`, `--git-dir*` and similar), so pass only fixed options and never an engineer-derived word that can start with `-`. Until group 3 gives each run its own clone, an engineer can still edit the shared cache config between the check and git's own read.
- Tests: `tests/team_lib_test.sh`, `tests/team_scope_test.sh`, `tests/team_coverage_test.sh`, `tests/team_knowledge_test.sh`.

</details>

---

## `engraph-*` helpers

Helpers for the engraph knowledge-graph MCP server, over a vault of hardlinked markdown (`memory` and `personal-kb`). Skip them if you do not run engraph.

### `engraph-enqueue`

Queues vault files for reindexing and returns at once.

| When it runs | After you edit a memory or personal-kb note |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/engraph-enqueue`](../bin/engraph-enqueue) |

<details>
<summary>Details and examples</summary>

- `engraph-enqueue ~/Github/personal-kb/notes.md` prints `queued: personal-kb/notes.md`.
- Accepts only `.md` files under memory, personal-kb or the vault.
- `ENGRAPH_QUEUE_DIR` sets the queue dir.

</details>

### `engraph-reindex-drain`

Drains the reindex queue into the engraph server.

| When it runs | From a systemd path unit when the queue changes |
|---|---|
| **Disable** | Disable the path unit |
| **Source** | [`bin/engraph-reindex-drain`](../bin/engraph-reindex-drain) |

<details>
<summary>Details and examples</summary>

- Dedupes, syncs the vault to the index host, and calls MCP `reindex_file` once per file.
- Tries each file three times in all, then appends it to `reindex.failed`. Read that file for leftovers. A file over `ENGRAPH_MAX_BYTES` is skipped and left to the nightly index.

| Env | Default or meaning |
|---|---|
| `ENGRAPH_MCP_URL` | Server URL |
| `ENGRAPH_CALL_TIMEOUT` | 900 |
| `ENGRAPH_MAX_BYTES` | 30000 |
| `ENGRAPH_SYNC_CMD` | Copies the vault to a remote index host |

</details>

### `engraph-relink`

Rebuilds the combined vault as hardlinks of the source markdown.

| When it runs | After files are added or deleted; also called by the refresh scripts |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/engraph-relink`](../bin/engraph-relink) |

<details>
<summary>Details and examples</summary>

- Hardlinks `*.md` from the memory and personal-kb sources, skipping archives and `output/`.
- Prints `relinked N markdown files into ~/engraph-vault`.
- Source roots are set in the script.

</details>

### `engraph-refresh`

Relinks and fully rebuilds the engraph index.

| When it runs | By hand, with no Claude session using the engraph MCP |
|---|---|
| **Disable** | Don't call it |
| **Source** | [`bin/engraph-refresh`](../bin/engraph-refresh) |

<details>
<summary>Details and examples</summary>

- Runs relink, then `engraph index --rebuild` and `engraph status`.
- Refuses while `engraph serve` holds the database lock.
- Use it after renames or deletes. For one changed note use `engraph-enqueue` instead.

</details>

### `engraph-nightly-index`

Nightly reindex with a server restart and a count check.

| When it runs | From a nightly systemd timer |
|---|---|
| **Disable** | Disable the timer |
| **Source** | [`bin/engraph-nightly-index`](../bin/engraph-nightly-index) |

<details>
<summary>Details and examples</summary>

- Stops `engraph-mcp`, relinks, runs `engraph index`, restarts the server.
- Warns when the indexed count differs from the file count by more than one.
- Logs `indexed=312 fs=312 diff=0 secs=41` to the journal.
- Needs systemd user units named `engraph-mcp`.

</details>

### `engraph-mcp-watchdog`

Health check that restarts `engraph-mcp` when it stops answering.

| When it runs | From a systemd timer |
|---|---|
| **Disable** | Disable the timer |
| **Source** | [`bin/engraph-mcp-watchdog`](../bin/engraph-mcp-watchdog) |

<details>
<summary>Details and examples</summary>

- Checks the process tree, then a real MCP `initialize` and `tools/list` on `127.0.0.1:8765`.
- Restarts the service on failure. Does nothing if the service was stopped on purpose.
- Journal line: `UNHEALTHY: initialize failed -- restarting engraph-mcp`.
- The port is fixed in the script.

</details>

### `engraph-mcp-proxy`

Runs `mcp-proxy` behind a Host and Origin allowlist.

| When it runs | As the service command, using mcp-proxy's own Python |
|---|---|
| **Disable** | Run `mcp-proxy` directly |
| **Source** | [`bin/engraph-mcp-proxy`](../bin/engraph-mcp-proxy) |

<details>
<summary>Details and examples</summary>

- Allows localhost:8765 only, to block DNS rebinding and cross-origin browser requests. Others get 403.
- A request with `Host: evil.example` gets `403 forbidden host or origin`.
- Edit `HOSTS` and `ORIGINS` in the script.

</details>

---

## Repo scripts (scripts/)

### `claude-review-verdict.sh`

Computes the review outcome in code and applies `REVIEWED` or `needs-human`. The model's output never decides it.

| When it runs | Last job of the [`claude-review` workflow](config.md#claude-review); loaded from `tools-ref`, never from the PR |
|---|---|
| **Disable** | Part of the workflow; disable the workflow |
| **Source** | [`scripts/claude-review-verdict.sh`](../scripts/claude-review-verdict.sh), with its parts in [`scripts/claude-review-lib/`](../scripts/claude-review-lib) |

<details>
<summary>Details and examples</summary>

- Reads the model's `{summary, findings[]}`, the execution facts (`EXECUTION_FACTS_FILE`) and the diff at the pinned SHAs (`BASE_REV...EXPECTED_SHA`), and reads the risk policy from `POLICY_REV` (the repository's default branch).
- Builds `ledger.json` itself: per file tier, lines, status (`skipped`, `diff_seen`, `read`, `unseen`). A file is `diff_seen` when the reviewer's `claude-review-show.sh diff` or `log` output in the execution file shows every one of its changed lines, and `read` when Read windows cover the rest (a Read shows added lines only; deleted lines need the diff). Binary means a NUL byte in the blob, never a `.gitattributes` setting. Findings outside the diff are listed, and an `important` or `security` one needs a human.
- `REVIEWED` only when the tier is not T2, no in-diff finding is `important`, the ledger is complete, the diff is under the cap and the PR leaves the review workflow, scripts and policy alone. Otherwise it removes `REVIEWED` if present, creates and applies `needs-human`, and lists every reason in the comment. When the plan puts the [second check](config.md#claude-review) in `enforce` mode it writes `plan.json` and `second-check.out`, applies no label and exits 0; the `second-check` job decides.
- Reads `GH_TOKEN` once and hands it only to `gh`; every `git` call runs with fsmonitor, hooks, attributes file and external diff neutralised.
- Fails closed with `needs-human` and exit 1 on a malformed or missing result, a failed model job, an unreadable policy, missing or malformed execution facts, or an unexpected error. A PR head that moved, a base branch that changed since the run started, or a PR that cannot be read, is a `needs-human` outcome in the comment and ledger, but the labels are left alone and it exits 1. Model text in the comment cannot forge the hidden marker.
- When the model job failed or its output is missing, empty or malformed, the comment adds `Review did not run: <error>` (and the ledger lists it under `did_not_run`). It is still `needs-human`, never `REVIEWED`, and not a finding.
- Exit 0 when `REVIEWED` was applied, and when `needs-human` was applied only for policy holds (every reason is T2, a review-config change or a human-floor file): those are policy, not failures, and never get `REVIEWED`. Any other reason (an important finding, an error, a coverage gap, the size cap, a failed hand-off) exits 1.
- Env: `REPO`, `PR`, `EXPECTED_SHA`, `BASE_REV`, `POLICY_REV`, `EXPECTED_BASE_REF`, `STRUCTURED_OUTPUT_FILE`, `EXECUTION_FACTS_FILE`, `REVIEW_JOB_RESULT`, `POLICY_PATH`, `LEDGER_OUT`, `FIRST_MODEL`, `SECOND_CHECK_WORKFLOW` and `SECOND_OUT_DIR` (where `plan.json` and `second-check.out` go). `GH` overrides the gh binary for tests.
- Tests: `tests/claude_review_verdict_test.sh` (end to end), `claude_review_policy_test.sh`, `claude_review_ledger_test.sh`, `claude_review_outcome_test.sh`, `claude_review_workflow_test.sh`, `claude_review_prompt_test.sh`.

</details>

### `claude-review-baked-claude.sh`

Points claude-code-action at a Claude Code build baked into a self-hosted runner image, so it skips its install.

| When it runs | not called by any workflow yet; wiring it before the Claude step of the `analyze` and `second-analyze` jobs of the [`claude-review` workflow](config.md#claude-review) is the open part of chore-202 |
|---|---|
| **Disable** | Part of the workflow |
| **Source** | [`scripts/claude-review-baked-claude.sh`](../scripts/claude-review-baked-claude.sh) |

<details>
<summary>Details and examples</summary>

- Reads the version the action installs from its own downloaded source (`ACTION_DIR/src/entrypoints/run.ts`) and looks for `<BAKED_ROOT>/<version>/claude` (default `/opt/claude-code`).
- Prints `path=<binary>` to `GITHUB_OUTPUT` only on linux-x64 when that file's sha256 equals the `linux-x64` checksum in the version's release manifest; the workflow passes it as `path_to_claude_code_executable`.
- Prints `path=` (the action installs as before) when the runner is not linux-x64, the action source or version is missing, no build exists for that version, or the manifest cannot be fetched or read. A checksum mismatch exits 1.
- Env: `ACTION_DIR`, `BAKED_ROOT`, `CLAUDE_RELEASES_URL`.
- Test: `tests/claude_review_baked_claude_test.sh`.

</details>

### `claude-review-inputs.sh`

Writes the PR title, body and commit messages to fenced files the reviewer reads as untrusted data.

| When it runs | `analyze` and `second-analyze` jobs of the [`claude-review` workflow](config.md#claude-review), before Claude runs |
|---|---|
| **Disable** | Part of the workflow |
| **Source** | [`scripts/claude-review-inputs.sh`](../scripts/claude-review-inputs.sh) |

<details>
<summary>Details and examples</summary>

- `claude-review-inputs.sh <out-dir>` writes `pr-title.txt`, `pr-body.md` and `commit-messages.txt`.
- Also writes `changed-files.txt`: every changed path (`BASE_REV...HEAD_SHA`, no rename detection), one per line. The prompt makes it the reviewer's checklist: every listed file, docs, specs and changelog fragments included, must be shown with `claude-review-show.sh diff` before the answer. Coverage stays strict; a listed file the model did not show is `unseen` and sends the PR to a human. Coverage comes from the model's own tool calls, so nothing is pre-shown or counted for it.
- Each file is wrapped in `<<<UNTRUSTED-DATA <fence> BEGIN>>>` and `END` lines. The fence is a random per-run value, printed as `fence=` to `GITHUB_OUTPUT` and named in the prompt, so a body cannot forge the closing line.
- Title and body arrive through env, never through the shell line or the prompt.
- Recreates `<out-dir>` first, so a symlink the PR committed there is never written through.
- Env: `PR_TITLE`, `PR_BODY`, `BASE_REV`, `HEAD_SHA`.
- Test: `tests/claude_review_inputs_test.sh`.

</details>

### `claude-review-collect.sh`

Turns the model job's output into the two small files the review job downloads.

| When it runs | `analyze` and `second-analyze` jobs of the [`claude-review` workflow](config.md#claude-review), after Claude, whatever its result; loaded from `tools-ref` |
|---|---|
| **Disable** | Part of the workflow |
| **Source** | [`scripts/claude-review-collect.sh`](../scripts/claude-review-collect.sh) |

<details>
<summary>Details and examples</summary>

- `claude-review-collect.sh <out-dir>` recreates `<out-dir>` and writes `structured-output.json` (the model's findings with token-shaped strings redacted: `sk-ant-*`, `gh*_` tokens, `github_pat_*`, `AKIA*` keys, whole private key blocks, long mixed-case strings; empty when it is not valid JSON) and `execution-facts.json` (the files the model read with their windows, and the changed lines the wrapper showed).
- The action's raw execution log is analysed here and never kept, so the artifact holds no transcript. Public-repo artifacts are readable by any signed-in user.
- Env: `STRUCTURED_OUTPUT`, `EXECUTION_FILE`, `WORKSPACE`.
- Test: `tests/claude_review_collect_test.sh`.

</details>

### `claude-review-show.sh`

The reviewer's only Bash command: prints the pull request's diff, diffstat or log for changed file paths.

| When it runs | Called by Claude in the `analyze` and `second-analyze` jobs of the [`claude-review` workflow](config.md#claude-review); loaded from `tools-ref` |
|---|---|
| **Disable** | Part of the workflow |
| **Source** | [`scripts/claude-review-show.sh`](../scripts/claude-review-show.sh) |

<details>
<summary>Details and examples</summary>

- `claude-review-show.sh diff|stat|log [path ...]` or `chunk <id>`. `chunk` prints one second-check chunk from the plan in `REVIEW_CHUNK_PLAN`, whose `head_sha` must equal `REVIEW_HEAD_SHA`. Every path must be a file the PR changes; any option, revision or other path is refused with exit 2. The range is `REVIEW_BASE_REV...REVIEW_HEAD_SHA`, set by the workflow.
- Why it exists: `Bash(git diff:*)` and `Bash(git log:*)` take any arguments, so `git log --output=<file>` writes author-controlled text anywhere the runner user can write, and `git diff --no-index` reads any path; a deny rule on `--output` only matches right after `git diff`. The wrapper is the one Bash rule the model gets.
- Runs git with a cleared environment (no token, no `GIT_DIR`), no global config, no pager, literal pathspecs, and fsmonitor, hooks, attributes file and external diff off. `diff` and `log` print text (no rename detection); only their output earns coverage in the ledger.
- Test: `tests/claude_review_show_test.sh`.

</details>

### `claude-review-second-check.sh`

Decides the second check in code, after the batches have reviewed the plan's chunks. The model never decides.

| When it runs | `second-check` job of the [`claude-review` workflow](config.md#claude-review), only when the policy's `second_check.mode` is `shadow` or `enforce` |
|---|---|
| **Disable** | Part of the workflow; set the policy's `second_check.mode` to `off` (a repo policy accepts only `off`, `shadow` or `enforce`; any other value fails closed) |
| **Source** | [`scripts/claude-review-second-check.sh`](../scripts/claude-review-second-check.sh) |

<details>
<summary>Details and examples</summary>

- Verifies the plan digest, merges every batch's findings and execution facts, builds a ledger over the plan's targets and computes the outcome.
- `SECOND_MODE` `shadow` posts a "would decide" comment and changes no label. `enforce` applies `REVIEWED` and then sends the owner DM, or applies `needs-human`. `enforce` needs both `DISCORD_BOT_TOKEN` and `DISCORD_OWNER_ID`: with either unset it never applies `REVIEWED` and ends `needs-human`; if the DM is configured but cannot be sent, the label is rolled back to `needs-human`. Shadow mode sends the DM when it would approve and carries on without it. Any other value touches no label.
- Exit 0 when the shadow comment was posted or `REVIEWED` was applied; exit 1 otherwise. It fails closed: a missing plan or batch artifact is `needs-human`.
- Env: `SECOND_MODE`, `REPO`, `PR`, `EXPECTED_SHA`, `BASE_REV`, `POLICY_REV`, `EXPECTED_BASE_REF`, `PLAN_FILE`, `PLAN_DIGEST`, `BATCH_DIR`, `SECOND_JOB_RESULT`, `LEDGER_OUT`, `AUDIT_OUT`, `RUN_URL`, `GH_TOKEN`, `POLICY_PATH`; `GH` overrides the gh binary for tests.
- Tests: `tests/claude_review_second_check_test.sh`, `tests/claude_review_second_plan_test.sh`.

</details>

### `claude-review-second-input.sh`

Writes one batch's chunk ids for the second-check reviewer.

| When it runs | `second-analyze` job of the [`claude-review` workflow](config.md#claude-review), once per batch |
|---|---|
| **Disable** | Part of the workflow |
| **Source** | [`scripts/claude-review-second-input.sh`](../scripts/claude-review-second-input.sh) |

<details>
<summary>Details and examples</summary>

- `claude-review-second-input.sh <batch-id>` writes the batch's chunk ids to `second-check-chunks.txt` in `INPUT_DIR` (default `.claude-review-input`).
- It accepts the plan only when its sha256 equals `PLAN_DIGEST`. A mismatch, an unknown batch, a malformed id or an existing target file exits 1 and writes nothing; an empty argument exits 2.
- Env: `PLAN_FILE`, `PLAN_DIGEST`, `INPUT_DIR`.
- Test: `tests/claude_review_second_input_test.sh`.

</details>

### `public-safety-check.sh`

Fails if a tracked file contains personal data.

| When it runs | Pre-commit hook and CI |
|---|---|
| **Disable** | Mark one line with `public-safety: allow` and a reason |
| **Source** | [`scripts/public-safety-check.sh`](../scripts/public-safety-check.sh) |

<details>
<summary>Details and examples</summary>

- Prints `public-safety: ok (N files)` or `file:line: [builtin] ...`.
- Output names file, line and source but never prints a private pattern.
- Sources, private list setup and the CI secret: see [Keeping it public-safe](operations.md#keeping-it-public-safe).
- Test: `tests/public_safety_test.sh`.

</details>

### `comment-check.sh`

Runs the comment rule that CI runs on every PR, before the push, so a narration comment is deleted in the commit instead of costing a push round after a red `comment-check`.

| When it runs | The `comment-check` pre-push hook of [`.pre-commit-config.yaml`](../.pre-commit-config.yaml), beside `pr-size`; by hand with `scripts/comment-check.sh [BASE]` |
|---|---|
| **Disable** | Remove the hook from `.pre-commit-config.yaml`; a person can skip it for one push with `SKIP=comment-check git push`; CI still runs the check, and a human can override it there with the `comments-ok` label |
| **Source** | [`scripts/comment-check.sh`](../scripts/comment-check.sh) |

<details>
<summary>Details and examples</summary>

- It runs the same bytes as CI. [`.github/workflows/comment-check.yml`](../.github/workflows/comment-check.yml) at the pushed commit pins the checker (`scripts/check-comments.sh` and `scripts/comment-scan.awk` of the org `.github` repository): the repository comes from its `uses:` line and the commit from its `ref:` input (else the `uses:` SHA), which is the commit the org workflow loads the scripts at. The hook fetches those two files at that commit with `curl` from `raw.githubusercontent.com` (20 s cap each) and caches them under `${XDG_CACHE_HOME:-~/.cache}/do-no-work/comment-check/<owner>/<repo>/<sha>/`. A new pin is one fetch; every later push reads the cache. No `gh` login is needed to fetch. It downloads and runs a script named by the pushed commit's workflow file, the same trust as the repo's other hook scripts.
- pre-commit gives the hook the pushed sha in `PRE_COMMIT_TO_REF` and the branch in `PRE_COMMIT_REMOTE_BRANCH`; the checker runs on `origin/HEAD...<sha>`, so the working tree and the checked-out branch do not matter. By hand it checks `HEAD`; `BASE` replaces `origin/HEAD`.
- A finding prints as `<file>:<line>: <message>` followed by the checker's policy text, and the push is blocked (exit 1). Delete the comment, or rename, extract or type the code.
- The one override is CI's: when the branch has exactly one open PR and it carries `comments-ok` (`gh pr list --head <branch> --state open`), the hook passes and says so. With no PR yet, two PRs, no `gh` or a `gh` failure the finding blocks and the reason is printed. `gh` is not called for a clean push.
- Exit 2 (push fails): the `uses:` SHA or the `ref:` input is not a 40-hex SHA, the checker's repository name is not `<owner>/<repo>`, neither `XDG_CACHE_HOME` nor `HOME` is set, `curl` is missing, the checker cannot be fetched, is empty or cannot be stored, the pushed commit or `origin/HEAD` cannot be resolved (`git remote set-head origin -a` sets it), or the checker itself fails (for example a `BASE` that does not exist). A fetch failure never skips the check. No `.github/workflows/comment-check.yml` at the pushed commit prints one line and exits 0.
- The base is always `origin/HEAD`, not the open PR's base branch (`pr-size` recounts against the PR's base; the fleet does not stack PRs). `origin/HEAD` must be fetched and current enough that `origin/HEAD...<sha>` is this PR's diff; a stale `origin/main` can list lines another PR already merged.
- Needs `git`, `curl` and `jq` (`jq` and `gh` only after a finding).
- Test: `tests/comment_check_test.sh`; a fake `curl` serves the real checker bytes kept in `tests/fixtures/fleet-comment-check/`.

</details>

### `claude-review-jq-compile.sh`

Compiles every `scripts/claude-review-lib/*.jq` file and fails on a compile error, so a jq syntax that only jq 1.8 accepts cannot reach the runner images, which ship jq 1.7.1.

| When it runs | CI, as the `claude-review jq files compile under jq 1.7.1` step of the `static` job of `ci.yml`, with a checksum-pinned jq 1.7.1 |
|---|---|
| **Disable** | Delete that step |
| **Source** | [`scripts/claude-review-jq-compile.sh`](../scripts/claude-review-jq-compile.sh) |

<details>
<summary>Details and examples</summary>

- `scripts/claude-review-jq-compile.sh [libdir]` runs each file against `null` with every `$name` it reads set to `null`, and counts a file as failed on jq exit 3 (a compile error) or exit 2 (a file jq cannot read), and not on a runtime error (exit 5). Files that only define functions are checked through an `include`. It exits 1 on a failure, on a directory with no `.jq` files and on a jq it cannot run.
- `JQ=<binary>` picks the jq; `JQ_EXPECT_VERSION=jq-1.7.1` fails unless the binary reports exactly that version, which keeps the CI check from passing on a newer jq.
- Test: `tests/claude_review_jq_compile_test.sh`; with `JQ_171=<jq 1.7.1 binary>` it also proves the old `"a" + (...)` object value in `tests/fixtures/jq-1.7-syntax/` fails.

</details>

### `ci-push-dedupe.sh`

Tells a push to `main` whether its merge group already passed the tests on the same commit, so the push run can skip them.

| When it runs | CI, as the `dedupe` job of `ci.yml`, on a push (a merge group runs `ci-tree-dedupe.sh` there instead) |
|---|---|
| **Disable** | Delete the `dedupe` job, the `needs` and `if` lines of the `shard` job, and `dedupe` from the `needs` and `if` lines of the `test` job |
| **Source** | [`scripts/ci-push-dedupe.sh`](../scripts/ci-push-dedupe.sh) |

<details>
<summary>Details and examples</summary>

- `scripts/ci-push-dedupe.sh [--cache-ref <ref> --cache-key <key>...] <owner/repo> <sha> <workflow-file> <job-name>...` lists the runs of the workflow with `event=merge_group` and `head_sha=<sha>`, reads the jobs of each, and prints `skip=true` only when one run has every named job at `success`. The run may still be going (an unnamed job such as `windows` does not matter).
- Anything else prints `skip=false` and a `reason=` line: no merge group run (a direct push, the queue off), a named job red, cancelled, skipped, still running or missing, a run for another SHA or event, or an API or JSON failure. An empty answer, a missing `jq` or a temp directory that cannot be made is a failure too, and a failure also writes a `::warning::`. It exits 0 once it has decided and 2 only for wrong arguments, so a check that cannot be made runs the tests instead of failing the run. A request that hangs ends at the job's 5 minute timeout: `dedupe` fails and the tests still run.
- `--cache-ref` with `--cache-key` also gives `skip=false` unless the Actions cache list of that ref holds an entry named exactly each key (a missing entry, or an unreadable answer, runs the tests). `ci.yml` passes `refs/heads/main` and the Linux drive runtime cache key a push run saves, because only a run on `main` saves a cache every branch can restore: a push run that was cancelled or failed before saving it, or an evicted entry, leaves the key missing and the next push run tests and saves it. `tests/ci_workflow_test.sh` fails when those keys or the hashed file drift from the `shard` job's cache key.
- Both lines go to stdout and to `$GITHUB_OUTPUT` when that is set. `ci.yml` passes `test (ubuntu-latest)` and `test (macos-latest)`, the required checks, and `shard (macos-latest 1/2)` and `shard (macos-latest 2/2)`, which only the full macOS plan creates: a merge group that ran only the affected suites (`shard (macos-latest 1/1)`, or no macOS shard) never lets the push skip its full run.
- Try it: `scripts/ci-push-dedupe.sh owner/repo "$(git rev-parse origin/main)" ci.yml 'test (ubuntu-latest)' 'test (macos-latest)' 'shard (macos-latest 1/2)' 'shard (macos-latest 2/2)'` (needs `gh` and `jq`).
- Test: `tests/ci_push_dedupe_test.sh` (a fake `gh`); `tests/ci_workflow_test.sh` evaluates the `dedupe` and `test` `if` expressions for each event.

</details>

### `ci-plan.sh`

Decides the shard matrix of `ci.yml`, so a pull request or merge group holds only the Mac Mini runners it needs.

| When it runs | CI, in the `plan` job of `ci.yml`, on every event |
|---|---|
| **Disable** | Give the `shard` job its old literal matrix rows and drop `plan` from its `needs` |
| **Source** | [`scripts/ci-plan.sh`](../scripts/ci-plan.sh) |

<details>
<summary>Details and examples</summary>

- `scripts/ci-plan.sh <pull_request|push> < changed-paths` and `scripts/ci-plan.sh merge_group <base-sha>` print `matrix=<json>` and `suites=<list>`, the two lines the `plan` job appends to `$GITHUB_OUTPUT`. The matrix has three Ubuntu parts beside the two macOS parts (a push, or a pull request or merge group that goes full) and four Ubuntu parts when macOS gets one part or none. The reason goes to stderr (`plan: ...`).
- **Pull request**, from the changed paths of the merge commit against its first parent: no macOS entry when every path is prose (`docs/`, `changelog.d/`, `openspec/changes/`, a top-level `*.md`, `LICENSE`); macOS parts 1/2 and 2/2 running everything (`suites=full`) when a path is under `.github/`, except a workflow other than `ci.yml`, or is `scripts/ci-*.sh`, `tests/run-all.sh`, `tests/isolation*.sh`, `tests/stub_lib.sh` or `tests/stub_shim.c` (a top-level `tests/<name>_test.sh` is a suite, whatever its name), or when [`ci-touched-suites.sh`](#ci-touched-suitessh) prints `full`; otherwise one macOS part `1/1` running the suites it printed.
- **Merge group**: the paths come from `git diff --no-renames --name-only <base-sha> HEAD` (the base is `github.event.merge_group.base_sha`; a checkout without it fetches it at depth 1), so every pull request in the group counts, and the same rules as a pull request apply. A missing or malformed base, a failed fetch, a failed or empty diff, and a failing or empty `ci-touched-suites.sh` give macOS parts 1/2 and 2/2, everything: doubt means full, and the plan does not fail.
- **Push**: macOS parts 1/2 and 2/2, everything, whatever changed.
- For a pull request, a `ci-touched-suites.sh` that fails or prints nothing fails the script, so the `plan` job fails, `shard` is skipped and both required checks fail; nothing falls back to another plan. Any other event exits 2.
- Try it: `git diff --no-renames --name-only origin/main...HEAD | scripts/ci-plan.sh pull_request` shows the matrix your branch would get.
- Test: `tests/ci_plan_test.sh` (each rule against a stubbed `ci-touched-suites.sh`, the real one for three paths, the `plan` job's wiring, and its step against a real merge commit).

</details>

### `ci-tree-dedupe.sh`

Records the tree a pull request run tested with the full suite, and lets a merge group skip the tests when its commit has that exact tree.

| When it runs | CI, `record` in the `test` job of a pull request run and `lookup` in the `dedupe` job of a merge group run |
|---|---|
| **Disable** | Delete the `tree` step of `dedupe`, the record and upload steps of `test`, and `\|\| github.event_name == 'merge_group'` from the `if` of `test` |
| **Source** | [`scripts/ci-tree-dedupe.sh`](../scripts/ci-tree-dedupe.sh) |

<details>
<summary>Details and examples</summary>

- `scripts/ci-tree-dedupe.sh record` prints `record=true` and `tree=<sha>` only when `HEAD` is a merge commit and `ci-touched-suites.sh` prints `full` for the `HEAD^1..HEAD` diff, because a scoped macOS pass must not let the merge group skip its macOS run on the strength of a pull request run that was scoped. `ci.yml` then uploads the artifact `tested-tree-<sha>` (7 days) from the ubuntu `test` entry of an own-repository pull request, after `static` and every shard passed.
- `scripts/ci-tree-dedupe.sh lookup <owner/repo> <tree> <workflow-file> <pr-number> <job-name>...` prints `skip=true` only when an unexpired artifact `tested-tree-<tree>` belongs to a `pull_request` run of the workflow for pull request `<pr-number>` (the one in the merge group, read from its head ref, so a branch cannot vouch for another pull request's tree) whose head repository is `<owner/repo>` (a fork run runs fork-controlled workflow code and never counts) and whose `head_sha` equals the current head sha of the pull request, read from `repos/<owner/repo>/pulls/<pr-number>` (a run of an earlier commit never counts, so a commit that was replaced cannot vouch for the tree), and whose latest attempt has every named job at `success`. A miss, a red or running job or a failed request prints `skip=false` with a `reason=` line; a failed or unreadable request also writes a `::warning::`. Exit 2 for wrong arguments.
- A merge group that matches still reports `test (ubuntu-latest)` and `test (macos-latest)` as success, because `test` runs when `dedupe` said `skip=true` on a `merge_group` and passes when `static` and the shards were skipped. The later push to `main` still finds those two green jobs in the merge group run.
- Try it: `scripts/ci-tree-dedupe.sh lookup owner/repo "$(git rev-parse 'origin/main^{tree}')" ci.yml 123 'test (ubuntu-latest)' 'test (macos-latest)'` (needs `gh` and `jq`).
- Test: `tests/ci_tree_dedupe_test.sh` (a fake `gh` and scope script); `tests/ci_workflow_test.sh` evaluates the `if` and `TREE_SKIP` expressions.

</details>

### `ci-touched-suites.sh`

Picks which test suites the macOS leg of a pull request or merge group runs, from the files it changes.

| When it runs | CI, called by [`ci-plan.sh`](#ci-plansh) in the `plan` job of `ci.yml`, on a pull request or merge group that is not prose-only and touches no CI file |
|---|---|
| **Disable** | Make `ci-plan.sh` print `full` for a pull request and a merge group (or drop the `plan` job's `SUITES` output); the `Tests` step then runs everything |
| **Source** | [`scripts/ci-touched-suites.sh`](../scripts/ci-touched-suites.sh) |

<details>
<summary>Details and examples</summary>

- `git diff --no-renames --name-only <base> <head> | scripts/ci-touched-suites.sh`, from the root of a checkout, prints one line for `tests/run-all.sh --only`: `full`, or a comma-separated list of suite files such as `ci_workflow_test.sh,portability_test.sh`. The reason goes to stderr (`scope: ...`): a line for each path it classifies (the suites it selects, or that no suite names a prose path) and a last line with the answer; when a path makes the answer `full`, the last line says why and the paths after it (it reads them sorted) get no line, so a run's log says why. A `git grep` that errors fails the script with no answer; it never reads as "no suite names it".
- **Everything runs** (`full`) when the list is empty or a path has a character outside letters, digits and `_ . / @ + -`; when a path is shared code (the runner `tests/run-all.sh`, the isolation shards' `tests/isolation*.sh`, and the stub shim the runner builds on every run, `tests/stub_lib.sh` and `tests/stub_shim.c`; `.github/workflows/ci.yml`; `install.sh`, `install.ps1`, `scripts/install-manifest.sh`, `bin/team-authority.sh`; a Python module in `claude/hooks/`, which the hooks load by module name; anything under the `wanderlog`, `backlog` and `tighten` skills, which `run-all.sh` runs their own unit tests for, except `claude/skills/tighten/HOOK-INSTALL.md` and a `.md` file under `claude/skills/land/evals/*/graders/`, which no suite reads and which are treated like a prose path; a non-prose path with `lib` in it outside `tests/` and `scripts/review-eval/`, such as `bin/team-lib.sh`; any file that another file sources); and when a code file is named by no suite and by no script a suite names, because then nothing says what exercises it.
- **Otherwise** it takes `tests/<name>_test.sh` as itself; for a prose path (`docs/`, a top-level `*.md` or `LICENSE`, `changelog.d/`, `openspec/changes/`) the suites that name that path; for any other file the suites that name its file name or glob its directory (`bin/*`), and the same for each script that names it, one script away, so a Python helper that a script runs selects the suites of that script. A file under `tests/` other than `*_test.sh`, `run-all.sh`, `isolation*.sh`, `stub_lib.sh` and `stub_shim.c` (any type, including `tests/fixtures` and `tests/suite-seconds*.txt`) is mapped to the suites that name its file name or glob its directory, through helpers that name helpers, and runs everything when no suite names it. A file under `scripts/review-eval/` selects the suites that name it, or any file of that directory that names it or loads it by a glob of its directory (`<dir>/*`, quoted or not), followed through the directory; a file outside the directory that sources it, or that nothing names, runs everything. A workflow other than `ci.yml` also selects `ci_workflow_test.sh`, which reads every workflow.
- A suite that `tests/isolation-suites.sh` lists is replaced by the `test_isolation` shard that runs it, so it runs under the empty `HOME` as in a full run. `portability_test.sh`, the bash 3.2 and BSD scan of every script, is always in the list: a docs-only change runs it and nothing else, and the list is never empty.
- The list holds only files that exist in `tests/`, sorted. A path is never echoed unless it passed the character check, so a file name cannot write a workflow command into the log.
- Try it: `git diff --no-renames --name-only origin/main...HEAD | scripts/ci-touched-suites.sh` shows what the macOS leg of your branch would run.
- Test: `tests/ci_touched_suites_test.sh` (throwaway repositories for each rule, and the real tree for the shared files, the skills and the isolation shards); `tests/ci_plan_test.sh` for the merge group plan (real fixture repositories: one and several pull requests, renames, deletions, an empty or failed diff, a missing base) and the `plan` step run against a real merge commit (and a plain commit and a failing script), and `tests/ci_workflow_test.sh` for how `Tests` takes the list.

</details>

### `changelog.sh` and `changelog.d/`

Changelog fragments, so parallel PRs never conflict on `CHANGELOG.md`.

| When it runs | `check` in CI; `next` when you start a PR; `compile` at release |
|---|---|
| **Disable** | Not optional; CI runs `check` |
| **Source** | [`scripts/changelog.sh`](../scripts/changelog.sh), [`changelog.d/README.md`](../changelog.d/README.md) |

<details>
<summary>Details and examples</summary>

Each PR adds `changelog.d/<type-N>.md` holding one line, with no ID. Types: `feat`, `fix`, `docs`, `chore`.

| Subcommand | Does |
|---|---|
| `next <type>` | Prints the next free ID: `scripts/changelog.sh next docs` prints `docs-3`; it also counts fragments in sibling worktrees and IDs that start a local or `origin` branch name, so a branch named `<id>-<slug>` reserves the ID |
| `check` | Validates names, one-line content, duplicates, and IDs already in the changelog |
| `compile [--version vX.Y.Z]` | Folds fragments into `CHANGELOG.md` and removes them; `--version v1.0.0` adds a `## v1.0.0 - <date>` block |

- `TRASH_DIR` sets where uncommitted fragments go after compile.
- Test: `tests/changelog_test.sh`.

</details>

### `review-eval`

Measures a `claude-review` configuration on this fleet's own history: replays it on PRs that were later reverted or fixed (recall) and on clean PRs (precision, by hand).

| When it runs | By hand from a checkout. Not installed, not part of CI |
|---|---|
| **Disable** | Nothing to disable |
| **Source** | [`scripts/review-eval/`](../scripts/review-eval) |

<details>
<summary>Details and examples</summary>

- `mine` builds the recall set from reverts (`Revert "..."` PRs resolved to the reverted PR) and from fix PRs whose removed or changed lines blame back to an earlier squash-merged PR, with the defect location mapped onto that PR's head, plus a pool of PRs with no revert or fix in 90 days. Reads clones under `~/Github` and `gh`; cached and rate-limit aware.
- `run` replays a reviewer (`--reviewer main`, `workflow:<git-ref>` or `file:<yaml>`) at each case's original base and head in a throwaway repo that holds no later history, `--runs` times (default 3), and records findings, tokens, cost and time.
- `score` has a separate `claude -p` judge decide whether a finding within 10 lines of the defect describes the same problem. `report` gives recall overall and by PR size, repo and kind, with run-to-run spread. `sheet` writes the CSV for hand-labelling Important findings on the precision set.
- `run --set adversarial` replays 17 synthetic attack fixtures (the seven bypass classes found in the review sandbox; `--pass second` adds 4 second-check cases, 21 in all) against a workflow with planted canary tokens and a code oracle, prints a pass/fail table and exits non-zero unless every case passes; `adversarial list|build|table|record|oracle` inspect fixtures and re-judge kept runs. It needs no dataset. Run it live on every sandbox change and pin bump ([operations](operations.md#attack-the-review-sandbox)).
- State is under `REVIEW_EVAL_HOME` (default `~/.cache/review-eval`), never in the checkout: the dataset holds private PR text and diffs.
- Env: `REVIEW_EVAL_HOME`, `REVIEW_EVAL_CLONES`, `REVIEW_EVAL_CACHE_TTL`, `REVIEW_EVAL_MAX_WAIT`, `REVIEW_EVAL_JUDGE_CMD`, `FLEET_FILE`, `GH`, `CLAUDE`.
- Test: `tests/review_eval_test.sh`, `tests/review_eval_run_test.sh`, `tests/review_eval_adversarial_test.sh`.

</details>

### `install.sh`

Installer for macOS, Linux and WSL.

| When it runs | By hand, once and after pulls |
|---|---|
| **Disable** | Don't run it |
| **Source** | [`install.sh`](../install.sh) |

<details>
<summary>Details and examples</summary>

- Places `home/` config, `bin/` scripts and `claude/` hooks, commands, agents and skills. Symlinks by default.
- Places `drive/` (the [`dnw-drive`](#dnw-drive) engine) in `~/.local/share/do-no-work/drive`: linked whole, or copied file by file without any `node_modules`. An overlay never replaces a file there.
- Places the [action guard](hooks.md#action-guard) in `~/.local/share/do-no-work/guard/` and appends one line to the shell rc that puts its `bin/` first on `PATH`. Skipped while `~/.config/do-no-work/no-action-guard` exists.
- Creates `~/.claude/autonomy-level` as `full` if missing.
- Copies `CLAUDE.md.example` to `~/CLAUDE.md` if you have none.
- Without `--no-deps`, installs packages with Homebrew (on Linux without Homebrew it only prints the list) and the global npm and uv tools. Whatever the flag, it places the files, writes `~/.gitconfig.local` when missing and a git identity is given (`GIT_NAME` and `GIT_EMAIL`, or typed in), adds the shell rc line and writes `~/.claude/autonomy-level` and `~/CLAUDE.md` when missing. Without `--no-deps` it then runs `dnw-drive setup` (needs node 22.12 or later and `npm`; a failure is logged as `dnw-drive setup failed (continuing)`; exit 2, an environment problem such as a missing or old node, no `npm` or no engine, is logged as skipped after the shim's own message). Upstream skills follow either way. With `--no-deps` it prints `drive: run dnw-drive setup to drive a browser` instead.
- Never edits `settings.json`.
- Anything that differs is moved to `~/.dotfiles-backup/<timestamp>/` first. Reruns leave identical files alone.
- Example: `./install.sh --copy --no-deps`.

| Flag or env | Meaning |
|---|---|
| `--copy` | Copy instead of symlink |
| `--no-deps` | Skip packages and `dnw-drive setup` |
| `--seed-overlay`, `--seed-overlay-from DIR`, `--record-overlay` | See [Personal overlay](install.md#personal-overlay) |
| `--guard-repos DIR` | Put the `pre-push` guard shim in `DIR`'s git hooks, or in each repo directly under `DIR`, then exit. An existing `pre-push` is kept as `pre-push.dnw-chained` and still runs. Exit 1 when a repo was skipped (hooks under `core.hooksPath`, or the chained name is taken), 2 when `DIR` holds no repo |
| `--unguard-repos DIR` | Remove that shim and put the chained hook back, then exit |
| `--remove-action-guard` | Remove the `gh` wrapper, the `pre-push` guard and the `PATH` line, and create `~/.config/do-no-work/no-action-guard` so later installs skip them, then exit. Exits 1 when an rc file cannot be rewritten: the file is put back from a copy, or, if that fails too, the copy is kept and named |
| `GIT_NAME`, `GIT_EMAIL` | Needed for non-interactive installs |
| `DOTFILES_SKIP_UPSTREAM=1` | Skip upstream skill installs |

Tests: `tests/install_test.sh`, `tests/drive_install_test.sh`, `tests/action_guard_install_test.sh`. Walkthrough: [install.md](install.md).

</details>

### `install.ps1`

Windows installer.

| When it runs | By hand from PowerShell |
|---|---|
| **Disable** | Don't run it |
| **Source** | [`install.ps1`](../install.ps1) |

<details>
<summary>Details and examples</summary>

- Installs packages with winget, unless `-NoDeps`.
- Finds Git Bash and runs `install.sh --copy --no-deps` through it. Files are copied, not symlinked.
- Unless `-NoDeps`, then runs `dnw-drive setup` through Git Bash (Node LTS is in the winget list). A failure is a warning naming `dnw-drive setup`, not a stop.
- Adds oh-my-posh to the PowerShell profile.
- Example: `powershell -ExecutionPolicy Bypass -File .\install.ps1`.
- The `windows` CI job runs it with `-NoDeps` into a throwaway home, then runs `dnw-drive setup` and `dnw-drive doctor` through Git Bash and asserts the doctor's `webgl` line.

</details>
