## Approach
Two failures are the same failure: the engineer cannot run what the repo needs, so it skips the check or stalls, and nobody sees it. The fix is a fact written by bash, not a promise written by a model: the repo declares its checks, the dispatcher grants exactly those commands, runs them itself after the PR exists, and records what it saw. Permissions stay deterministic (`dontAsk` plus an explicit list), so a run never waits on a prompt and never depends on a classifier.

## `.claude/team.json`
Read by the dispatcher, only from the default branch of its clone cache:

```json
{
  "checks": [
    {"name": "test", "run": "go test ./..."},
    {"name": "lint", "run": "golangci-lint run", "timeout": 600}
  ],
  "allow": ["Bash(docker compose:*)"]
}
```

The source is `git show origin/HEAD:.claude/team.json` after the fetch that already runs for every new run, and again at each resume. The worktree copy is never read, so an engineer that edits the file in its worktree changes nothing for this run: the stored copy `runs/<key>.declared` is what the prompt, the allowlist and the gate use. A change reaches the engineer only after a person merges it. An unreadable `origin/HEAD` or a file over 20000 bytes fails the run; only "the path does not exist at a readable commit" counts as absent (`git cat-file -e` after `git rev-parse --verify origin/HEAD^{commit}`), so an error is never read as "no file".

Validation is one jq program in `bin/team-lib.sh` (`team_checks_parse`), strict: unknown keys fail, every limit in the spec is a failure with the first problem named, nothing is clipped or defaulted past `timeout`. An invalid file fails the run with `invalid .claude/team.json: <problem>` and the `needs-human` comment carries it.

| Check | Why |
|---|---|
| `Bash`, `Bash(*)`, `Bash(:*)`, wildcard-first | arbitrary command, defeats the list |
| `rm`, `sudo`, `su`, `doas` | the global hard denies, and their siblings |
| `curl`, `wget`, `ssh`, `scp`, `nc`, `ncat`, `socat` | network and remote shells: a definition of done does not need them, and the owner can still grant one fleet-wide through `eng_allowed_tools` |
| a runner as the first word: `env`, `xargs`, `timeout`, `nice`, `nohup`, `eval`, `exec`, `command`, `builtin`, `time`, `stdbuf`, `watch`, `script`, `setsid`, `ionice`, `flock` | each executes its arguments as a command, so a prefix rule on it grants every command, and the first word of a deny rule no longer matches (`env git push origin main`) |
| an interpreter or shell (`bash`, `sh`, `zsh`, `python`, `node`, `perl`, `ruby`, `php`, `lua`, `awk`...) with a wildcard or a flag straight after it | `-c`, `-e`, `-m`, `--eval`, `-p` run a string of code, which defeats every prefix deny rule (`bash -c 'git push origin main'`). `bash tests/*`, `python scripts/run.py:*` and `node scripts/build.js:*` stay valid. A check that needs `python -m pytest` has to name the tool (`pytest`, `uv run pytest`, `make test`) or a script; no exact-rule exception, because the exception is the part that gets abused |
| `find` with a wildcard or an action (`-exec`, `-delete`, `-fprint`...) | the docs list these as actions a prefix rule cannot safely approve ([permissions](https://code.claude.com/docs/en/permissions#exec-wrappers-and-find-actions)); an exact rule without `*` stays valid |
| a `*` before the end of a rule | Claude Code matches everything before the first `*` as written and warns about an allow rule with a `*` before the subcommand, so an allow rule keeps its wildcard at the end |
| overlap with `DENY_RULES` or the hard-deny list | `gh:*`, `gh pr:*`, `git:*`, `git push:*` would widen past a deny; the deny still wins in `--settings`, but the file shows an intent the owner has to look at |
| a check named `comments` | the built-in comment check cannot be shadowed |

The hard-deny list is a constant in `bin/team-lib.sh` that mirrors the `Bash(...)` entries of `claude/settings.example.json`; a test fails when the example gains or loses one, so the two cannot drift unseen. `DENY_RULES` itself is unchanged.

## Rule derivation
A check command becomes the narrowest rule its first words allow, per segment (split on `&&`, `||`, `;`, `|`), so the engineer can run exactly what the repo declared and its obvious variants (`go test ./pkg/...`) and nothing wider: `go test ./...` gives `Bash(go test:*)`, `npm run lint` gives `Bash(npm run lint:*)`, `pnpm -r test` gives `Bash(pnpm:*)` (the flag stops the subcommand words), `./scripts/check.sh` gives `Bash(./scripts/check.sh:*)`. Leading `NAME=value` words are skipped. `$(`, backticks, subshells and empty segments are refused: the owner puts those in a script and declares the script. A derived rule must pass the `allow` rule checks, which is why `bash -c "make test"` is refused and `make test` is not.

The same function suggests the rule for a denied command, so what the comment tells the owner to add is exactly what a declared check would have granted.

## Permission mode
`--permission-mode dontAsk` stays: every call that is not allowed is denied at once, and nothing ever waits for an answer. The alternatives, with sources:

- `bypassPermissions` disables the permission system, so allow and deny rules stop deciding (Claude Code docs, Permission modes: "Disables most permission prompts and safety checks"). It is for isolated containers and would make the deny list advisory. Not used, and a test fails if it appears.
- `auto` has a classifier model review actions (Permission modes). Reasons it is not used for unattended engineers: (1) on entering auto mode Claude Code drops broad allow rules, including package-manager run commands and wildcarded interpreters, which are exactly the grants this design adds, and replaces them with the classifier's judgement; (2) the verdict is a model call per action, so the same command can pass today and be blocked tomorrow, and an engineer that "never stalls" must be deterministic; (3) after repeated blocks (3 in a row, 20 total) auto mode pauses and, without a permission host, "keeps working past a threshold" or ends the turn with `permissions.denyInsteadOfPrompting` (Permission modes, headless docs), which is a stall by another name; (4) it needs a supported model, the classifier service and no `disableAutoMode` in managed settings, so a run could start failing on a settings change elsewhere; (5) it widens the surface where the untrusted issue text can talk a model into an action. No config flag is added: a second mode would double the test matrix for no use today, and a flag can be added by a later change if the owner wants the experiment.
- `dontAsk` is documented for exactly this: "Auto-denies every tool call that would otherwise prompt you", designed for CI, with `--allowedTools` entries and `permissions.allow` rules still running (headless docs, Auto-approve tools).

## Environment
The engineer and the checks the dispatcher runs both execute code the owner did not write: the engineer's own `go test`, `npm test` or `make` runs repo code just as the gate does. Both used to inherit the dispatcher's whole environment, so `AWS_*`, `NPM_TOKEN`, `SSH_AUTH_SOCK` and `GH_TOKEN` were one `env` call away. The engineer now starts under `env -i` with an allowlist (`team_env_collect`): `PATH`, locale, `TERM`, `TMPDIR`, `TZ`, `USER`, `LOGNAME`, `SHELL`, the real `HOME`, `CLAUDE_*`, `ANTHROPIC_API_KEY`, `ANTHROPIC_BASE_URL`, `DNW_*`, `XDG_*` and the two team directory variables, plus the owner's `eng_env` names and the repo's `env` names.

The engineer keeps the real `HOME`. Its user-level hooks, its `claude` login and its `gh` auth live there, and a scratch `HOME` would silently drop the guard hooks the previous section depends on. So the engineer's `gh` must authenticate from `gh`'s own config under `HOME` (or list `GH_TOKEN` in `eng_env`), and an `ssh` git remote needs `SSH_AUTH_SOCK` in `eng_env`. `CLAUDE_*` passes because the OAuth token (`claude setup-token`) and the owner's hook tunables are `CLAUDE_*` variables.

Two ways to widen it, with different trust. `eng_env` is the owner's config, trusted, any name, exact or a trailing `*` prefix. `env` in `.claude/team.json` is repo-controlled, so it is validated against a deny pattern (names with `TOKEN`, `SECRET`, `KEY`, `PASSWORD`, `PASSWD`, `CREDENTIAL`, the `AWS_`, `SSH_`, `GH_`, `GITHUB_`, `ANTHROPIC_`, `CLAUDE`, `GIT_`, `LD_`, `DYLD_`, `BASH_` and `NPM_CONFIG_` prefixes, and `HOME`, `PATH` and similar shell variables) and only names the dispatcher already holds are passed: a repo names a variable, it never supplies a value. The pattern over-matches on purpose (`MONKEY` is refused); a repo that needs such a name asks the owner for `eng_env`.

What this does not do: the engineer runs as the owner, so it can still read `~/.config/gh/hosts.yml` or `~/.ssh` by path. Removing variables closes the cheap leak, not the same-user file read. The docs say so.

## Git config
The engineer may write to the clone's `.git` (a linked worktree shares the clone's config and hooks directory), and the dispatcher runs git there afterwards. `core.fsmonitor`, `core.hooksPath` and `core.sshCommand` run a program on `git status`, `git fetch`, `git worktree add` and `git diff`, so a planted entry turns the next dispatcher tick into code execution outside any sandbox (I confirmed that `status`, `fetch`, `worktree add` and `diff` run the fsmonitor program and `rev-parse`, `merge-base`, `rev-list`, `symbolic-ref` and `cat-file` do not). Three layers: the deny list blocks `git config` and `git -c` for the engineer (a prefix rule that cannot see `git -C x config`, so it is not the control); every dispatcher git call overrides the three keys with `-c`, and `safe-worktree-remove`, which runs `git status`, gets the same three through `GIT_CONFIG_COUNT` (git 2.31 or newer); and the dangerous local entries of a clone are recorded once and compared before each use. A mismatch refuses the run with the entries named instead of removing them, because the owner may have added an LFS filter on purpose, and a baseline file is the smallest thing the owner can edit to accept it. The baseline is taken right after the dispatcher creates the clone, from its own clone before any engineer exists. A clone with no baseline (a cache from before this change, or a deleted file) is not trusted on first sight: it is recorded as empty only when it has none of the dangerous entries, so an upgrade does not break a clean cache and a poisoned one is refused with the entries named.

## Deny patterns
Claude Code's current rule syntax allows `*` anywhere in a Bash rule, matches it against any text including spaces, and applies a deny rule when any subcommand of a compound command matches ([Wildcard patterns, Compound commands](https://code.claude.com/docs/en/permissions#wildcard-patterns)). A prefix rule such as `Bash(git push origin main:*)` therefore misses `git push -u origin main`, `git push origin HEAD:main` and `git -C . push origin main`. The per-run deny list now holds mid-pattern rules: a `git push` that holds `main` or `master` as a word or as the target of a refspec, `--force` or `-f` after the remote, `--mirror` and `--all`, and `--no-verify` in any git subcommand, with `git commit -n` and a word that starts `-n`. `git -C`, `--git-dir`, `--work-tree` and `--config-env` are denied outright, because they put the subcommand where a pattern does not look (the docs name `git -C . push origin main` as a form a `Bash(git push *)` rule does not stop). The patterns need a word boundary, so `git push origin feat-48-admin-domain` is not caught by the `main` rules. The docs also say a Bash rule is not a security boundary (`bash -c`, `/usr/bin/git`): the allowlist in `dontAsk` mode keeps `bash -c` and absolute paths off the table, the rule validator refuses the repo rules that would reopen them, and the gate's pre-commit re-run catches a skipped hook. Not caught, and said so in `docs/team.md`: short flag clusters such as `git commit -an`, and a push of the current branch when it is `main`.

`tests/team_deny_rules_test.sh` holds a small model of the documented matching (checked against the table in the docs) and a list of dangerous and ordinary commands: every dangerous one must match a deny rule and no ordinary one may.

## Hooks always run
The owner's guard hooks (`autonomy-gate`, push guard, merge gate, secrets) load in headless runs because the run does not pass `--bare`, which is the only thing that skips hooks from settings ("Add `--bare` ... to skip auto-discovery of your hooks"; headless docs), and does not pass `--setting-sources`, which could drop the user source. `--settings <file>` is applied above the user, project and local files and below managed settings, and list-valued keys (`permissions.allow`, `permissions.deny`, hooks) merge across files instead of replacing (Settings, Settings precedence and "Lists merge instead of overriding"). So the per-run file adds `team-context-budget.sh` and the deny list next to the user's own hooks. I could not observe this live: the sandbox this change was written in refuses to start a nested `claude`, so the claim rests on those docs plus tests that pin the argv (no `--bare`, no `--setting-sources`, no `bypassPermissions`) and the generated file (no `disableAllHooks`). A live check is on the follow-up list.

Git hooks: the worktree is created from the default branch, so `.pre-commit-config.yaml` is visible there. `prepare_worktree` runs `pre-commit install` and a missing binary or a failed install fails the run before any model call, so a hook that would have blocked a commit cannot be skipped by accident. `pre-commit install` writes to the clone's shared hooks directory, which is idempotent for concurrent runs and which pre-commit refuses (loudly) when `core.hooksPath` is set. The engineer prompt and `eng.md` forbid `--no-verify`, and the existing guard hooks block it too; a repo whose hooks need a tool the host lacks fails visibly, which is the point.

## Proof gate
Runs in `finalize_pr`, after the Lessons check and before `conclude pr`, once per finalisation, zero tokens:

1. Nothing ahead of `origin/HEAD` in the worktree: record `checks.status` `skipped`, run ends `pr`. A real engineer always commits; this keeps the gate out of fixtures that never do, and a skipped gate is visible, not a pass.
2. The worktree must be at the PR head: `gh pr view --json headRefOid` equals `git rev-parse HEAD` and `git status --porcelain --untracked-files=no` is empty. Otherwise the checks would test something else than the PR, so the gate fails and says which commits differ.
3. Each stored check runs through the existing `run_bounded` as `bash -c "<run>"` in the worktree, with the credential variables unset, stdout and stderr merged. Exit 0 is `pass`, 124 `timeout`, anything else `fail`. Output is kept in full in `runs/<key>.checks.log` (a tail of at most 200 KB per check).
4. `comments` runs `check-comments.sh origin/HEAD HEAD` from the cache. Exit 0 is `pass`; the checker prints one GitHub `::error` line per hit, which the PR comment quotes.
5. Any non-pass: one `gh pr comment` (fenced tails, 40 lines and 3000 bytes per failing check, marked `## team checks`), then `conclude blocked "proof gate failed: <names>" <pr-url>`, which labels the issue `needs-human` and comments. The record keeps `pr` so `team-status` links it.

Why not resume the engineer once with the failure as input: the resume flow keys on a `handoff` status and a `HANDOFF.md` the engineer wrote, and the question flow (feat-45) is changing the modes around it. A third entry would couple this change to code that is moving, and a gate that fails after the engineer already believed it was done is the case where a person should look. The failure comment and the kept log are the input for the next run if the owner relabels `ready`.

The gate executes code the PR changed (a test file, a `Makefile`) as the dispatcher's user, outside Claude's permission system. That is the trust the engineer's own `make`, `npm` and `go` grants already carry, with one difference: the engineer runs under the owner's hooks and the dispatcher does not. The mitigation is small and honest: credential variables are removed from the child environment, the checks come from the default branch, the timeout kills the process tree, and the docs say it is not a sandbox. A host that needs more should run the dispatcher in a container.

## Comment check
The fleet's CI runs `check-comments.sh "origin/<base>"` from a checkout of `nathan-iel-tran/.github` at a pinned commit through the reusable `comment-check.yml`. The dispatcher does the same with the same two files: `gh api -H 'Accept: application/vnd.github.raw+json' repos/<repo>/contents/scripts/<file>?ref=<commit>`, written to `$TEAM_STATE_DIR/comment-check/<commit>/` through a temp file and a rename, reused afterwards, so only the first run on a host needs the network and a commit's contents never change. The commit is a constant next to `DEFAULT_TOOLS`, equal to the one in this repo's `.github/workflows/comment-check.yml`. The pinned checker has no allow-pattern input, so there is nothing for a repo to add; `comments-ok` stays a PR label a person applies in CI, which the dispatcher does not read. The fleet's bump tooling should bump the constant with the workflow pin; that is a follow-up, not hidden here.

The gate and `eng.md` agree because they come from the same sentence of policy: no comments by default, license header, public API doc, linked external constraint, suppression with a reason. The engineer is told why ("a comment that justifies a workaround reads as permission for the next one: fix the root cause"); the gate is what makes it more than advice.

## Denials
`claude -p --output-format json` prints one result object per run into `runs/<key>.log` (stderr shares the file). `permission_denials` is documented on the result message as an array of `{tool_name, tool_use_id, tool_input}` ("the final result message lists them in `permission_denials`", headless docs; `SDKPermissionDenial`, Agent SDK TypeScript reference). Recording takes the part of the log after the last `== <time> start` line, reads every line with `fromjson?`, keeps objects (or array elements) with `type` `result`, and records tool, and for `Bash` the command, for other tools `file_path` or `pattern`, never content. I could not capture a real result in the sandbox, so the fixtures follow the documented shape, and a test with a line that is not JSON, one with no field and one with an array shows the parser tolerates the variants without inventing denials. The first real denial on the owner's host is the live check.

The comment on a `blocked` or `failed` run lists the denied commands and the rules to add. The owner opens a PR on the repo that adds them to `.claude/team.json`; the next run picks them up from the default branch. Nothing is added by the dispatcher.

## Status
Records gain `checks` (`status`, `results`, `head`, `at`) and `denials`. `team-status` prints `checks=<status>` and `denied=<n>` in the count column and up to five `denied` lines under the run lines. Both come from the record, so the command still never calls `gh` or `claude`.

## Compatibility
- Existing `tests/team_dispatch_test.sh` cases pass unchanged: with no `.claude/team.json` the argv equals today's, the settings deny list is identical, and the gate skips a worktree with no commits. The new behaviour is tested in new suites with their own fixture; `fix-37` splits the old suite and a shared edit would conflict.
- No change to question code, chief files or `claude/agents/chief*.md`; `hand_to_human` gains one appended paragraph and `finalize_pr` one call.

## Tests
`tests/team_checks_parse_test.sh` (validation, derivation, hard-deny drift), `tests/team_checks_run_test.sh` (allowlist, default-branch read, pre-commit, denials, fallback, prompt), `tests/team_proof_gate_test.sh` (gate, comment check with a pinned copy of the fleet checker under `tests/fixtures/fleet-comment-check/`), `tests/team_eng_prompt_test.sh` and `tests/team_status_checks_test.sh`. They use a throwaway `HOME`, config, state and clone remotes with fake `gh` and `claude`; none touches the network or the real home.

## Open items
- A live run to confirm the user-level hooks and a real `permission_denials` entry on a host.
- Bump the comment-check pin in the dispatcher with the workflow pin.
- A fleet-wide `allow` for network tools stays in the private `eng_allowed_tools`.
