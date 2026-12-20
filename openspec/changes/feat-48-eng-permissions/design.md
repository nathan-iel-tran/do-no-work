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

The source is GitHub, never local git state. The engineer has `Bash(git:*)` and can run arbitrary code (`npx`, `make`, `go run`), so anything in the shared clone (refs, `refs/replace`, config, objects) or in the state directory it can reach, it can rewrite. At every run, resume and gate the dispatcher asks GitHub for the default branch (`gh api repos/<repo>`) and its head (`gh api repos/<repo>/commits/heads/<branch>`, qualified so a tag named like the branch is never read), takes the URL from `gh repo view --json url`, fetches that exact sha by that URL, and checks `git rev-parse <sha>^{commit}` equals the sha it asked for. `.claude/team.json` and `.pre-commit-config.yaml` are read with `gh api repos/<repo>/contents/<path>?ref=<sha>` and base64-decoded, and new worktrees are created at that sha. Every dispatcher git call runs with `GIT_NO_REPLACE_OBJECTS=1`, so `git replace` cannot swap a blob or a commit. Only a 404 for the path at that sha counts as absent; any other error, an answer that is not a commit id or a path that is not a file fails the run with a reason, so an error is never read as "no file". The worktree copy is never read, so an engineer that edits the file changes nothing for this run: the stored copy `runs/<key>.declared` is what the prompt and the allowlist use. A change reaches the engineer only after a person merges it. `remote.origin.url` is not used for anything.

Validation is one jq program in `bin/team-lib.sh` (`team_checks_parse`), strict: unknown keys fail, every limit in the spec is a failure with the first problem named, nothing is clipped or defaulted past `timeout`. An invalid file fails the run with `invalid .claude/team.json: <problem>` and the `needs-human` comment carries it.

| Check | Why |
|---|---|
| `Bash`, `Bash(*)`, `Bash(:*)`, wildcard-first | arbitrary command, defeats the list |
| `rm`, `sudo`, `su`, `doas` | the global hard denies, and their siblings |
| `curl`, `wget`, `ssh`, `scp`, `nc`, `ncat`, `socat` | network and remote shells: a definition of done does not need them, and the owner can still grant one fleet-wide through `eng_allowed_tools` |
| `bash:*`, `sh:*`, `env:*`, `xargs:*`, ... | a wrapper with a wildcard runs anything; `bash tests/run.sh:*` style rules with a literal argument stay valid |
| a `*` anywhere but one trailing `:*` or ` *` | Claude Code globs it: `c*:*` is curl, `bas*:*` is bash -c, `bash tests/*` reaches `tests/../x`. Deny rules keep their mid-pattern globs; they are written by the dispatcher, never read from a repo |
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
The engineer may write to the clone's `.git` (a linked worktree shares the clone's config and hooks directory), and the dispatcher runs git there afterwards. `core.fsmonitor`, `core.hooksPath` and `core.sshCommand` run a program on `git status`, `git fetch`, `git worktree add` and `git diff`, so a planted entry turns the next dispatcher tick into code execution outside any sandbox (I confirmed that `status`, `fetch`, `worktree add` and `diff` run the fsmonitor program and `rev-parse`, `merge-base`, `rev-list`, `symbolic-ref` and `cat-file` do not). Three layers: the deny list blocks `git config`, `git -c`, `git --work-tree`, `git --git-dir` and `git replace` for the engineer (prefix rules that cannot see `git -C x config`, so they are not the control); every dispatcher git call overrides the three keys with `-c` and sets `GIT_NO_REPLACE_OBJECTS=1`, and `safe-worktree-remove`, which runs `git status`, gets the same through `GIT_CONFIG_COUNT` (git 2.31 or newer); and the local config of a clone is checked before each use against an allowlist, not a denylist: `core.repositoryformatversion`, `filemode`, `bare`, `logallrefupdates`, `ignorecase`, `precomposeunicode` and `symlinks`, the clone's `remote.origin.url`, the exact default `remote.origin.fetch` refspec, and `branch.*.remote` and `branch.*.merge`. Anything else is refused, includes are not followed (so an `include.path` shows and is refused), and so are a non-empty `objects/info/alternates` and an `info/grafts` file (`core.alternateRefsCommand` runs a program during fetch negotiation for each alternate, and a denylist cannot list every such key). `-c core.alternateRefsCommand=` stays in `GIT_HARD` as defence in depth, and `GIT_TERMINAL_PROMPT=0` makes a missing `gh auth setup-git` fail rather than hang. There is no stored baseline, because a baseline file in the state directory is something the engineer can rewrite or delete (and have silently re-recorded). A planted entry refuses the run with the entries named instead of removing them.

## Hooks always run
The owner's guard hooks (`autonomy-gate`, push guard, merge gate, secrets) load in headless runs because the run does not pass `--bare`, which is the only thing that skips hooks from settings ("Add `--bare` ... to skip auto-discovery of your hooks"; headless docs), and does not pass `--setting-sources`, which could drop the user source. `--settings <file>` is applied above the user, project and local files and below managed settings, and list-valued keys (`permissions.allow`, `permissions.deny`, hooks) merge across files instead of replacing (Settings, Settings precedence and "Lists merge instead of overriding"). So the per-run file adds `team-context-budget.sh` and the deny list next to the user's own hooks. I could not observe this live: the sandbox this change was written in refuses to start a nested `claude`, so the claim rests on those docs plus tests that pin the argv (no `--bare`, no `--setting-sources`, no `bypassPermissions`) and the generated file (no `disableAllHooks`). A live check is on the follow-up list.

Git hooks: the worktree is created from the default branch, so `.pre-commit-config.yaml` is visible there. `prepare_worktree` runs `pre-commit install` and a missing binary or a failed install fails the run before any model call, so a hook that would have blocked a commit cannot be skipped by accident. `pre-commit install` writes to the clone's shared hooks directory, which is idempotent for concurrent runs and which pre-commit refuses (loudly) when `core.hooksPath` is set. The engineer prompt and `eng.md` forbid `--no-verify`, and the existing guard hooks block it too; a repo whose hooks need a tool the host lacks fails visibly, which is the point.

## Proof gate
Runs in `finalize_pr`, after the Lessons check and before `conclude pr`, once per finalisation, zero tokens:

1. Nothing ahead of the default branch head in the worktree: record `checks.status` `skipped`, run ends `pr`. A real engineer always commits; this keeps the gate out of fixtures that never do, and a skipped gate is visible, not a pass.
2. The worktree must be at the PR head: `gh pr view --json headRefOid` equals `git rev-parse HEAD` and `git status --porcelain --untracked-files=no` is empty. Otherwise the checks would test something else than the PR, so the gate fails and says which commits differ.
3. Each stored check runs through the existing `run_bounded` as `bash -c "<run>"` in the worktree, with the credential variables unset, stdout and stderr merged. Exit 0 is `pass`, 124 `timeout`, anything else `fail`. Output is kept in full in `runs/<key>.checks.log` (a tail of at most 200 KB per check).
4. `comments` runs `check-comments.sh <default branch head sha> HEAD` from the cache. Exit 0 is `pass`; the checker prints one GitHub `::error` line per hit, which the PR comment quotes.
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

### What the config checks do not close

The checks narrow planting and run before every use of a shared clone, immediately before the fetch and `git worktree add`, and before gc removes a worktree (whose `git status` could otherwise run a planted clean filter). Between a check and the next git command a second live engineer on the same clone cache can still write config, so this is a race that the checks make smaller and do not remove. The own-clone-per-run design in `feat-56` group 3 (PR 109) closes it. `credential.helper` is not overridden on the command line, because the fetch needs the helper `gh auth setup-git` installs in the global config; a local `credential.*` entry is refused by the allowlist. Forks (`remote.upstream.*`) and `extensions.relativeWorktrees` are refused as unlisted keys.
