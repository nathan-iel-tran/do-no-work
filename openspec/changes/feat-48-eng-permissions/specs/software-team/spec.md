## ADDED Requirements

### Requirement: Repo-declared checks
A repo SHALL declare its definition of done in `.claude/team.json`, an object with optional `checks` (at most 12 objects `{name, run, timeout}`: `name` matches `^[a-z0-9][a-z0-9_-]{0,31}$` and is unique, `run` is a single-line string of 1 to 400 characters without control characters, `timeout` is an optional integer of 1 to 3600 seconds) and optional `allow` (at most 40 strings of the form `Bash(<command>)`) and optional `env` (at most 20 environment variable names matching `^[A-Za-z_][A-Za-z0-9_]{0,63}$`, none containing `TOKEN`, `SECRET`, `KEY`, `PASSWORD`, `PASSWD` or `CREDENTIAL`, none starting with `AWS_`, `SSH_`, `GH_`, `GITHUB_`, `ANTHROPIC_`, `CLAUDE`, `GIT_`, `LD_`, `DYLD_`, `BASH_` or `NPM_CONFIG_` in any letter case, and none of `HOME`, `PATH`, `IFS`, `ENV`, `SHELLOPTS`, `BASHOPTS`, `PS4`, `PROMPT_COMMAND`, `CDPATH`, `GLOBIGNORE`). Before it starts or resumes a run, `team-dispatch` SHALL read that file from GitHub (`gh api repos/<repo>/contents/<path>?ref=<sha>`, where `<sha>` is the head of the default branch that `gh api repos/<repo>` and `repos/<repo>/commits/<branch>` report), never from the engineer's worktree and never from a local ref, config, object or state file an engineer can write, SHALL reject a file over 20000 bytes, unparsable JSON, an unknown key, and any entry that breaks these limits, and SHALL fail the run with a reason that begins `invalid .claude/team.json:` and names the first problem. An `allow` rule and every command segment of a check SHALL be accepted only when its command starts with one of: a script path from the repo root (no leading `/`, no `..`, no empty component), which SHALL be a regular file (not a symlink or directory) at that path at that commit, as GitHub's directory listing reports it; `bash`, `sh`, `zsh`, `dash`, `python`, `python3`, `node`, `ruby` or `perl` followed by such a script path, with no later word that starts with `-` or `+`; `pytest`, `ruff`, `mypy`, `black`, `flake8`, `isort`, `pyright`, `eslint`, `tsc`, `jest`, `vitest`, `shellcheck`, `golangci-lint`, `gofmt` or `openspec`; `prettier --check`; `go` followed by `test`, `build`, `vet` or `fmt`; `cargo` followed by `test`, `build`, `check`, `clippy`, `fmt` or `doc`; `npm`, `pnpm` or `yarn` followed by `test`, `ci`, `install` or `run <script name>`; `make <target>` followed only by plain targets and `-j[N]`, `-k`, `-s`, `-n`, `-B`; `uv run` followed by one of the runners above; or, in a check only, `cd <directory inside the repo>`. Everything else SHALL be rejected, including a leading `NAME=value` word and any command that is not in that list (`env`, `xargs`, `timeout`, `find`, `tee`, `git`, `gh`, `docker`, `npx`, other interpreters). An `allow` rule SHALL also be rejected when its command is empty, starts with a wildcard (`Bash`, `Bash(*)` and `Bash(:*)` included), holds a character outside letters, digits and `_ . / : * = @ + -` and space, is longer than 100 characters, holds a `*` anywhere but as the last characters `:*` or a space and `*`, or overlaps a rule in `DENY_RULES` or the global hard-deny list (two rules overlap when one command is a prefix of the other, up to the first `*`). A check command SHALL be split on `&&`, `||`, `;`, `|` and `&` (after removing redirections such as `2>&1`, `&>` and `|&`), every part SHALL pass, and the scripts it names SHALL be checked against the default branch like those of `allow` rules. A file that GitHub reports as absent (HTTP 404) at that commit SHALL fall back to the default list, and the run record and log SHALL say `no declared checks`; any other GitHub error, a missing default branch, an answer that is not a commit id, a path that is not a file, or a fetch that does not bring that commit SHALL fail the run with the reason and never count as an absent file.

#### Scenario: Valid file
- **WHEN** the default branch holds `{"checks":[{"name":"test","run":"go test ./..."}],"allow":["Bash(pnpm test:*)"]}`
- **THEN** the run starts and its record names the declared check

#### Scenario: Read from the default branch
- **WHEN** the default branch declares `go test ./...` and the engineer edits `.claude/team.json` in its worktree to declare `curl-all`
- **THEN** the rules, the prompt and the gate of this run use `go test ./...`

#### Scenario: Rule matching a deny
- **WHEN** `allow` holds `Bash(gh api:*)`, `Bash(git push --force:*)`, `Bash(gh:*)`, `Bash(git:*)` or `Bash(rm:*)`
- **THEN** the run is not started and fails with `invalid .claude/team.json:` and the rule

#### Scenario: Blanket rule
- **WHEN** `allow` holds `Bash`, `Bash(*)`, `Bash(:*)` or `Bash(bash:*)`
- **THEN** the run fails with `invalid .claude/team.json:` and the rule

#### Scenario: Interpreter with a flag or a wildcard
- **WHEN** `allow` holds `Bash(bash -c:*)`, `Bash(sh -c:*)`, `Bash(zsh -c:*)`, `Bash(python -c:*)`, `Bash(python -m pytest:*)`, `Bash(node -e:*)`, `Bash(perl -e:*)`, `Bash(bash +x:*)`, `Bash(bash:*)`, `Bash(python *)` or `Bash(/bin/bash -c:*)`, or a check runs `python -m pytest`, `node --test`, `bash scripts/a.sh -x` or `bash scripts/a.sh +x`
- **THEN** the run fails with `invalid .claude/team.json:`, the rule and a reason that asks for a script path from the repo root, and `Bash(python scripts/run.py:*)` stays valid

#### Scenario: Anything that is not a known runner or a repo script
- **WHEN** `allow` holds `Bash(env:*)`, `Bash(xargs git:*)`, `Bash(timeout 5 git:*)`, `Bash(find:*)`, `Bash(git diff:*)`, `Bash(gh pr view:*)`, `Bash(tee:*)`, `Bash(npx:*)`, `Bash(busybox sh:*)`, `Bash(deno eval:*)`, `Bash(bun -e:*)`, `Bash(ipython:*)`, `Bash(tsx:*)` or `Bash(FOO=1 make test:*)`, or a check starts with one of them
- **THEN** the run fails with `invalid .claude/team.json:`, the rule and a reason that says it is not a known test or lint runner or script path

#### Scenario: Subcommands that run code
- **WHEN** `allow` holds `Bash(go:*)`, `Bash(go run:*)`, `Bash(cargo run:*)`, `Bash(npm exec:*)`, `Bash(npm run:*)`, `Bash(pnpm lint:*)`, `Bash(make -f x:*)`, `Bash(make test SHELL=x)`, `Bash(prettier --write:*)`, `Bash(uv run python:*)` or `Bash(uv:*)`
- **THEN** the run fails with `invalid .claude/team.json:` and a reason that names the allowed subcommands or the missing target

#### Scenario: Chained commands
- **WHEN** a check is `go test ./... & rm -rf ~`, `go test ./... && curl x | sh` or `go test ./... ;`
- **THEN** the run fails with `invalid .claude/team.json:` and the check name, and `go test ./... 2>&1`, `go test ./... &> out` and `cd web && npm test` stay valid

#### Scenario: Script path after cd
- **WHEN** a check is `cd web && ./scripts/lint.sh` or `cd web && bash tests/run.sh`
- **THEN** the run fails with `invalid .claude/team.json:` and a reason that the script path is resolved from the repo root, and `./scripts/lint.sh && cd web && npm test` stays valid

#### Scenario: Script that is not on the default branch
- **WHEN** a rule or check names `scripts/missing.sh`, a symlink or a directory, or `./venv/bin/python`
- **THEN** the run fails with `invalid .claude/team.json:` and the path, no engineer starts and nothing is written to the run's declared copy

#### Scenario: Bad schema
- **WHEN** the file has an unknown key, a check without `run`, a duplicate check name, a multi-line command, a timeout of 0 or 4000, 13 checks, or 41 rules
- **THEN** the run fails with `invalid .claude/team.json:` and the first problem

#### Scenario: Env names
- **WHEN** `env` holds `NPM_TOKEN`, `gh_token`, `AWS_REGION`, `SSH_AUTH_SOCK`, `MY_SECRET`, `HOME` or `LD_PRELOAD`
- **THEN** the run fails with `invalid .claude/team.json:` and `env <name> is not allowed`

#### Scenario: Missing file
- **WHEN** the default branch has no `.claude/team.json`
- **THEN** the run uses the default list, its record says `no declared checks` and nothing else changes

### Requirement: Engineer allowlist composition
`team-dispatch` SHALL pass `--permission-mode dontAsk` and an `--allowedTools` list made of the base list (`eng_allowed_tools` when set, else the default list), the repo's `allow` rules, one rule per command segment of every declared check, and `Bash(pre-commit:*)` when the default branch has `.pre-commit-config.yaml`, with duplicates dropped. Each part of a check command (split as above) SHALL give one rule: a script path gives `Bash(<path>:*)`, an interpreter gives `Bash(<interpreter> <script>:*)`, `go test ./...` gives `Bash(go test:*)`, `npm run lint` gives `Bash(npm run lint:*)`, `make test -j4` gives `Bash(make test:*)`, `prettier --check .` gives `Bash(prettier --check:*)`, `uv run pytest -q` gives `Bash(uv run pytest:*)`, and `cd <directory>` gives none; a runner that takes any arguments gives its name and up to two following words made of lowercase letters, digits, `_` and `-` (`golangci-lint run` gives `Bash(golangci-lint run:*)`). A command with `$(`, a backtick, `<(`, `>(`, a subshell or a segment with no command word SHALL be invalid, and a derived rule SHALL pass the same checks as an `allow` rule. The generated settings file's deny list SHALL be `DENY_RULES`, which holds `Bash(gh pr merge:*)`, `Bash(gh issue edit:*)`, `Bash(gh pr edit:*)`, `Bash(gh label:*)`, `Bash(gh api:*)`, `Bash(git config:*)`, `Bash(git -c:*)`, `Bash(git -*)` (every git global option, so none can precede `push` or `commit`), `Bash(git * --no-v*)` (`--no-verify` and every abbreviation git accepts, in any subcommand), `Bash(git commit -n*)`, `Bash(git commit * -n*)`, and for `git push` patterns that deny any `refs/heads/` or `heads/` ref, `main` or `master` as a word or after `:` or `+`, `--force` and `-f` as words, and the abbreviations `--m*`, `--b*` and `--al*` of `--mirror`, `--branches` and `--all`, and a repo rule that overlaps one SHALL be rejected. No run SHALL use `bypassPermissions`, `--dangerously-skip-permissions` or `--permission-mode auto`.

#### Scenario: Rules reach the argv
- **WHEN** the repo declares `allow` `Bash(pnpm install:*)` and checks `go test ./...` and `golangci-lint run`
- **THEN** `--allowedTools` holds the default list, `Bash(pnpm install:*)`, `Bash(go test:*)` and `Bash(golangci-lint run:*)`, once each

#### Scenario: Compound check
- **WHEN** a check is `cd web && npm run lint && go vet ./...`
- **THEN** the list gains `Bash(npm run lint:*)` and `Bash(go vet:*)` and no rule for `cd`

#### Scenario: Check that cannot be derived
- **WHEN** a check is `go test $(go list ./...)` or `bash -c "make test"`
- **THEN** the run fails with `invalid .claude/team.json:` and the check name

#### Scenario: Custom base list
- **WHEN** `eng_allowed_tools` is `["Read"]` and the repo has no `.claude/team.json`
- **THEN** `--allowedTools` is `Read`

#### Scenario: Mode is fixed
- **WHEN** any run starts
- **THEN** the argv holds `--permission-mode dontAsk` and none of `bypassPermissions`, `--dangerously-skip-permissions`, `--bare` or `--setting-sources`

### Requirement: Engineer environment
`team-dispatch` SHALL start the engineer with `env -i` and only these variables when the dispatcher has them: `PATH`, `LANG`, `LANGUAGE`, `LC_*`, `TERM`, `TMPDIR`, `TZ`, `USER`, `LOGNAME`, `SHELL`, `CLAUDE_*`, `ANTHROPIC_API_KEY`, `ANTHROPIC_BASE_URL`, `DNW_*`, `XDG_*`, `TEAM_CONFIG_DIR`, `TEAM_STATE_DIR`, every name (exact, or with a trailing `*` for a prefix) in the owner's `eng_env` config key, every name in the run's stored `env`, the run's own `DNW_TEAM_ROLE` and `TEAM_KEY`, and the dispatcher's real `HOME`. Every other variable, including `AWS_*`, `NPM_TOKEN`, `SSH_AUTH_SOCK`, `GH_TOKEN` and `GITHUB_TOKEN`, SHALL be absent from the engineer's environment. `eng_env` SHALL be an array of names, each with an optional trailing `*`, and defaults to empty. A name in a repo's `env` that the dispatcher does not have SHALL not be created.

#### Scenario: Secrets absent
- **WHEN** the dispatcher environment holds `AWS_SECRET_ACCESS_KEY`, `NPM_TOKEN`, `SSH_AUTH_SOCK`, `GH_TOKEN`, `GITHUB_TOKEN` and `CLAUDE_CODE_OAUTH_TOKEN`
- **THEN** the engineer's environment holds `CLAUDE_CODE_OAUTH_TOKEN`, `PATH`, `HOME`, `DNW_TEAM_ROLE` and `TEAM_KEY` and none of the others

#### Scenario: Owner opt-in
- **WHEN** `eng_env` is `["GH_TOKEN"]` and the dispatcher holds `GH_TOKEN`
- **THEN** the engineer receives `GH_TOKEN`, unless the dispatcher minted an engineer App token for the run, in which case the minted token replaces the dispatcher's value

#### Scenario: Repo opt-in
- **WHEN** the repo's `env` is `["GOFLAGS"]` and the dispatcher holds `GOFLAGS`
- **THEN** the engineer receives `GOFLAGS`, and no other unlisted variable

### Requirement: Planted git config is refused, not prevented
The per-run deny list SHALL include `Bash(git config:*)`, `Bash(git -c:*)` and `Bash(git -*)` (every git global option as a class), and `--no-verify` (and any abbreviation git accepts), `git commit -n`, and for `git push` any `heads/` or `refs/heads/` ref, `main` or `master` as a word or after `:` or `+`, `--force`, `-f`, a refspec to `main` or `master` that is followed by another word (`git push origin HEAD:main -u`, `:main -q`, `+HEAD:main -v`) and the abbreviations of `--mirror`, `--branches` and `--all`; the guard hooks remain the control for a combined short flag such as `-an`. Every git command `team-dispatch` runs on a clone cache or an engineer worktree SHALL override `core.fsmonitor` to `false`, `core.hooksPath` to `/dev/null`, `core.sshCommand` to `ssh` and `core.alternateRefsCommand` to empty on its command line, SHALL set `GIT_NO_REPLACE_OBJECTS=1`, `GIT_TERMINAL_PROMPT=0` and askpass programs that fail, and SHALL fetch with `protocol.file.allow=never`. The dispatcher SHALL keep no git config baseline: before a clone cache is used, immediately before a fetch and before `git worktree add`, before every resume and before garbage collection removes a worktree, it SHALL read the local and worktree git config without following includes and SHALL end the run `failed` (or, in garbage collection, leave the worktree alone) with the entries named when any key is not `core.repositoryformatversion`, `core.filemode`, `core.bare`, `core.logallrefupdates`, `core.ignorecase`, `core.precomposeunicode`, `core.symlinks`, `remote.origin.url`, `remote.origin.fetch` with the value `+refs/heads/*:refs/remotes/origin/*`, `branch.<name>.remote` or `branch.<name>.merge`, or when `objects/info/alternates` is not empty or `info/grafts` exists. A fork remote (`remote.upstream.*`) and `extensions.relativeWorktrees` are refused the same way. The dispatcher SHALL never use `origin`'s configured URL or any local ref to decide what to read or what to base a worktree on, and the per-run deny list SHALL also include `Bash(git --work-tree:*)`, `Bash(git --git-dir:*)` and `Bash(git replace:*)` as defence in depth (`Bash(git -*)` already blocks every git global option).

This narrows what an engineer can plant. It does not close the race: a second live engineer sharing the clone cache can write config between a check and the next git command. The own-clone-per-run design of `feat-56` (group 3, PR 109) closes it.

#### Scenario: Planted fsmonitor
- **WHEN** a run leaves `core.fsmonitor` in the clone's config and the next run for the repo starts
- **THEN** the next run ends `failed`, its reason names `core.fsmonitor`, no engineer starts and the program is never executed

#### Scenario: Resume
- **WHEN** a handed-off worktree's config gained `core.hooksPath`
- **THEN** the resume ends `failed` naming `core.hookspath` and no engineer starts

### Requirement: The default branch must be protected
Before `team-dispatch` starts or resumes a run in a repo it SHALL read the rules that apply to the default branch (the default branch the remote reports, not `origin/HEAD` of its clone cache) with `gh api repos/<repo>/rules/branches/<branch>` and, when they leave a gap, the classic protection with `gh api repos/<repo>/branches/<branch>/protection`. The branch SHALL count as protected only when, between them, direct pushes are blocked (a `pull_request` or `update` rule, or required pull request reviews; push restrictions alone SHALL NOT count), force pushes are blocked (`non_fast_forward`, or force pushes disallowed) and deletion is blocked (`deletion`, or deletions disallowed), and classic protection SHALL count only when it applies to administrators. A branch that is not protected, a response that is not valid JSON and any API error other than "Branch not protected" SHALL fail the run before an engineer starts, with a reason that names the repo, the branch and what is missing or why it could not be verified, and the issue SHALL get `needs-human`. A rules or protection response that cannot be evaluated (including one too large to pass on a command line) SHALL fail the run the same way. The check runs at start and resume only; it does not re-run while an engineer works.

#### Scenario: Protected by rulesets
- **WHEN** the default branch has `pull_request`, `non_fast_forward` and `deletion` rules
- **THEN** the run starts and the classic protection endpoint is not called

#### Scenario: Not protected
- **WHEN** the default branch has no rules and no classic protection
- **THEN** the run ends `failed` with `not protected, missing direct pushes, force pushes, deletion`, no engineer starts and the issue is `needs-human`

#### Scenario: Protection that administrators can bypass
- **WHEN** only classic protection exists and `enforce_admins` is off
- **THEN** the run ends `failed` and the reason says administrators can bypass the branch protection

#### Scenario: API error
- **WHEN** the rules or the protection endpoint answers with an HTTP error, or the rules are not JSON
- **THEN** the run ends `failed` with `cannot verify the protection` and no engineer starts

#### Scenario: Resume
- **WHEN** a handed-off run resumes after the protection was removed
- **THEN** the resume ends `failed` and no engineer starts again

### Requirement: Git hooks run for engineers
When the default branch has `.pre-commit-config.yaml`, `team-dispatch` SHALL run `pre-commit install` in a new worktree before the engineer starts, and a missing `pre-commit` or a failed install SHALL fail the run with a reason that says so. The engineer SHALL never bypass a hook (`--no-verify`). The run SHALL load the owner's user-level hooks next to the per-run settings file, so the argv holds neither `--bare` nor `--setting-sources`.

#### Scenario: Pre-commit config
- **WHEN** the worktree has `.pre-commit-config.yaml`
- **THEN** `pre-commit install` ran in the worktree before `claude` started

#### Scenario: Install fails
- **WHEN** `pre-commit install` exits non-zero, or `pre-commit` is not on `PATH`
- **THEN** no engineer starts and the run is `failed` with reason `pre-commit install failed:` or `pre-commit is not installed`

#### Scenario: No config
- **WHEN** the repo has no `.pre-commit-config.yaml`
- **THEN** `pre-commit` is never called

### Requirement: Denied commands are visible
When a run ends, `team-dispatch` SHALL read the `permission_denials` of the claude JSON result in that run's part of `runs/<key>.log` (entries with `tool_name` and `tool_input`) and record at most 20 distinct entries as `denials` in the run record: the tool name and, for `Bash`, the command, for other tools the file path or pattern, clipped to 300 characters, never file content. A run that ends `blocked` or `failed` with denials SHALL get, in its `needs-human` issue comment, the denied commands and the `allow` rules to add to `.claude/team.json`, derived as for a check command and kept only when they pass the same validation and are not already in the run's allowlist. The dispatcher SHALL never edit the repo's file and SHALL never add a rule to a later run itself. `team-status` SHALL list the denials of each run.

#### Scenario: Denial parsed
- **WHEN** the result holds one `permission_denials` entry for `Bash` with command `pnpm test --filter api`
- **THEN** the record's `denials` holds that command and `team-status` lists it

#### Scenario: Blocked with denials
- **WHEN** the run ends `blocked` and a denial for `pnpm test` was recorded
- **THEN** the issue comment names `pnpm test` and suggests `Bash(pnpm test:*)` for the `allow` array of `.claude/team.json`, and the repo's file is untouched

#### Scenario: Denial that must not be suggested
- **WHEN** the denied command is `rm -rf build` or `gh api repos/x`
- **THEN** the comment lists it with no suggested rule

#### Scenario: No result JSON
- **WHEN** the log has no parsable result line
- **THEN** the record has no `denials` and nothing is invented

### Requirement: Engineer checks and comment discipline
`claude/agents/eng.md` SHALL tell the engineer to run every check the prompt lists before it opens the PR and to paste their raw output under `## Proof`; to write `blocked` with the exact command when a needed command is denied, instead of working around it; never to bypass a git hook; to write no comments by default and keep only a license header, a public API doc comment, a constraint forced by something it cannot change with a link, and a suppression with a reason; to delete every other comment (narration, banners, commented-out code, a TODO with no ticket, prose that explains surprising code) in each file it touches; and to treat a comment that justifies a workaround as a sign to fix the root cause, not to copy the pattern. The prompt SHALL list the declared checks as `<name>: <command>` lines, and no issue text.

#### Scenario: Agent file checked
- **WHEN** the agents test reads `claude/agents/eng.md`
- **THEN** it finds the check step, `## Proof`, the denied-command `blocked` rule, `--no-verify`, the comment policy and the workaround sentence, and the body is under 120 lines

#### Scenario: Prompt lists the checks
- **WHEN** the repo declares checks `test` and `lint`
- **THEN** the prompt holds a `test:` and a `lint:` line with their commands

### Requirement: Proof gate on engineer PRs
After a run ends with result `pr` and the Lessons check passes, `team-dispatch` SHALL, with no model call, first resolve the default branch head from GitHub and fetch it (a failure fails the gate) and then run in the worktree at the PR head: every check stored for the run, with its timeout (default 900 seconds), then `pre-commit run -c <copy of .pre-commit-config.yaml read from GitHub at the default branch head> --from-ref <merge-base with the default branch head> --to-ref HEAD` as the check `pre-commit` when the default branch has that file, then the comment check. Each check SHALL start under `env -i` with only `PATH`, the locale variables, `TERM`, `TMPDIR`, `TZ`, `USER`, `LOGNAME`, `SHELL`, the repo's `env` names the dispatcher holds, a scratch `HOME` that is not the owner's, per-run cache locations (`GOMODCACHE`, `GOCACHE`, `npm_config_cache`, `UV_CACHE_DIR`, `PIP_CACHE_DIR`, `PRE_COMMIT_HOME`, `CARGO_HOME`, `XDG_CACHE_HOME`) under `<state>/cache/<run>`, `RUSTUP_HOME` when the owner has one, and `GIT_CONFIG_*` entries that set `core.fsmonitor` to `false`, `core.hooksPath` to `/dev/null` and `core.sshCommand` to `ssh`. No other variable, and in particular none of `CLAUDE_*`, `ANTHROPIC_*`, `GH_TOKEN`, `GITHUB_TOKEN`, `AWS_*`, `NPM_TOKEN` and `SSH_AUTH_SOCK`, SHALL reach a check. The gate SHALL fail closed on the sandbox: when `bwrap` is installed and a probe run succeeds, each check SHALL run under it with the root read-only, the worktree, the scratch home, the run's cache directory and the temporary directories writable, each existing file of `~/.netrc`, `~/.git-credentials`, `~/.npmrc` and `~/.pypirc` replaced by `/dev/null`, each existing directory of `~/.docker`, `~/.kube`, `~/.aws`, `~/.ssh`, `~/.gnupg`, `~/.password-store`, `~/.config`, `~/.claude` and `~/.local/share/keyrings` replaced by an empty directory, and `/mnt` replaced by an empty directory on WSL; otherwise no check SHALL run and the run SHALL end `blocked` with a reason that starts `no sandbox`, unless the owner's config sets `allow_unsandboxed_checks` to `true`, in which case the checks run without a sandbox and the run record says `sandbox` `none`. `allow_unsandboxed_checks` SHALL be read from the owner's config only; `.claude/team.json` SHALL reject it as an unknown key. A result `pr` with no commit ahead of the default branch head SHALL fail the gate, as SHALL a worktree that cannot be compared with `refs/dnw/default`, and one whose local git config holds an entry the dispatcher recorded as absent. The worktree HEAD SHALL equal the PR's `headRefOid`, the PR SHALL not come from another repository, the PR's `headRefName` SHALL equal the worktree's branch when the worktree is on a branch, and the worktree SHALL have no uncommitted change to a tracked file; if not, the gate fails and no check runs. The same comparison, and the git config comparison, SHALL be repeated after the last check, and a head that moved SHALL fail the gate. Every git command the gate runs SHALL override the three keys above. Output SHALL go to `runs/<key>.checks.log`, at most the last 262144 bytes of each check, with a note when the start was dropped, and the result SHALL say `truncated`. When any check fails, times out or cannot run, the dispatcher SHALL post one PR comment naming each failing check with a fenced tail of at most 40 lines and 3000 bytes, SHALL end the run `blocked` with reason `proof gate failed: <names>` (so the issue gets `needs-human` and a comment) and SHALL never record `pr`. When all pass, the run record SHALL hold `checks` with status `passed` and each result. The gate SHALL run once per finalisation and SHALL NOT resume the engineer. A failed PR comment is logged and does not turn a failure into a pass. A check named `pre-commit` in `.claude/team.json` SHALL be rejected like one named `comments`. `--gc` SHALL remove the run's cache directory with its worktree.

#### Scenario: Failing check
- **WHEN** the run ends `pr`, the declared `test` check exits 1 and the other passes
- **THEN** the PR gets one comment that names `test` with its output tail, the record is `blocked` with `proof gate failed: test`, the issue has `needs-human`, and no `pr` record is written

#### Scenario: Passing checks
- **WHEN** every declared check exits 0 and the comment check is clean
- **THEN** the record is `pr` with `checks.status` `passed` and one result per check, and `runs/<key>.checks.log` holds the output

#### Scenario: Timeout
- **WHEN** a check outlives its timeout
- **THEN** it is killed and reported as `timeout` in the PR comment, and the gate fails

#### Scenario: Head mismatch
- **WHEN** the worktree HEAD differs from the PR's `headRefOid`
- **THEN** no check runs, the gate fails with a reason that names both commits

#### Scenario: Claimed PR is not the run's
- **WHEN** the engineer's result names a PR but the worktree has no commit ahead of the default branch, or the PR's head branch is another branch than the worktree's, or the PR comes from a fork
- **THEN** no check runs and the gate fails with a reason that says which

#### Scenario: Secrets absent from a check
- **WHEN** the dispatcher environment holds `AWS_SECRET_ACCESS_KEY`, `NPM_TOKEN`, `SSH_AUTH_SOCK`, `GH_TOKEN`, `GITHUB_TOKEN`, `CLAUDE_CODE_OAUTH_TOKEN` and `ANTHROPIC_API_KEY`
- **THEN** a check that prints its environment shows none of them, and its `HOME` is a scratch directory without the owner's `~/.npmrc`

#### Scenario: Repo env names
- **WHEN** the repo's `env` is `["MYREPO_FLAG"]` and the dispatcher holds `MYREPO_FLAG`
- **THEN** a check sees `MYREPO_FLAG` and no other unlisted variable

#### Scenario: Output cap
- **WHEN** a check prints 600000 bytes and exits 1, or prints 80 megabytes
- **THEN** `runs/<key>.checks.log` holds at most the last 262144 bytes of it with a truncation note, its result says `truncated`, and the PR comment holds at most 3000 bytes of it

#### Scenario: Skipped hook caught
- **WHEN** the repo has `.pre-commit-config.yaml` and a hook fails when run over the PR's commits
- **THEN** the gate fails on `pre-commit` and the PR comment holds the hook output, whatever the commit did to skip it

#### Scenario: Sandbox
- **WHEN** `bwrap` works on the host
- **THEN** the checks run under it, each existing credential file is empty and each credential directory empty inside, the record says `sandbox` `bwrap`, and on WSL `/mnt` is empty too

#### Scenario: Sandbox namespaces and writable paths
- **WHEN** the checks run under `bwrap`
- **THEN** they run in their own PID and IPC namespace with a `/proc` that shows none of the dispatcher's processes, a child that detached with `setsid` is gone when the check ends (on macOS, with no PID namespace, the check's session is killed on timeout and on completion, so a double-forked child is gone too, but a child that calls `setsid` itself is not caught), `/tmp`, `/var/tmp` and `/run` are empty, the dispatcher's scratch directory is empty except a per-run `home` and `tmp` that are the only writable paths besides the worktree and the run's cache, `TMPDIR` is that per-run `tmp`, the dispatcher's state directory stays readable (read-only) even when it lies under `/tmp`, and the probe that decides whether `bwrap` works runs the same argument list as the real call

#### Scenario: A check swaps the worktree git pointer
- **WHEN** a check replaces or rewrites the worktree's `.git` so it no longer holds `gitdir: <the worktree's admin directory in the dispatcher's clone>`
- **THEN** the gate ends `blocked` with a reason naming the `.git` pointer, no later pre-commit or comment check runs on it, and every git call of the gate and the built-in pre-commit and comment checks uses that admin directory as `GIT_DIR` and the worktree as `GIT_WORK_TREE`, while the declared checks get neither, so their own `git init` and commits stay in their own directories

#### Scenario: Seatbelt on macOS
- **WHEN** the host is macOS and `sandbox-exec` works
- **THEN** the checks run in a new session (a process group the dispatcher kills on timeout and on completion) with stdin `/dev/null` under `sandbox-exec -f <profile>`; the profile starts from `(deny default)` with no `file-ioctl` and no `mach-lookup` except `com.apple.trustd` and `com.apple.trustd.agent`, denies outbound connects to path unix sockets except `/private/var/run/mDNSResponder` and sockets under the four writable trees, denies exec of `launchctl`, `open` and `osascript`, allows writes only to `/dev/null` and to the real paths of the worktree, the scratch home, the run's cache and the per-run `TMPDIR` (not `/private/tmp`, `/private/var/tmp` or the shared per-user temporary directory, and never `/dev/tty`), denies the dispatcher's scratch directory except those, denies writes to the worktree's `.git`, denies reads and writes of each existing credential path (for a symlinked file, or a symlink anywhere inside a hidden directory, the link and its final target; a symlink loop fails the gate closed), and the record says `sandbox` `seatbelt`

#### Scenario: A check cannot escape the macOS sandbox
- **WHEN** a check running under the macOS profile tries `launchctl submit`, `open`, `osascript`, a hard link or a symlink write to a file outside the writable trees, a write to `/private/tmp` or the shared per-user temporary directory, a write to the worktree's `.git`, a connect to a unix socket by path (ssh-agent, a docker socket) or a read through a symlinked hidden file
- **THEN** each fails and no launchd job is created, while DNS and TLS (curl, git, Go) still work

#### Scenario: No sandbox fails closed
- **WHEN** no sandbox works and `allow_unsandboxed_checks` is not set
- **THEN** no check runs and the PR code never executes, the run ends `blocked` with a reason that starts `no sandbox`, the issue has `needs-human`, and the PR comment names `allow_unsandboxed_checks`

#### Scenario: Owner opt-in
- **WHEN** no sandbox works and the owner config sets `allow_unsandboxed_checks`
- **THEN** the checks run with the scrubbed environment only and the record says `sandbox` `none`, and a repo's `.claude/team.json` that sets the key is refused as an unknown key

#### Scenario: Per-run caches
- **WHEN** the owner has Go and npm caches and a check prints its environment
- **THEN** `GOMODCACHE` and `npm_config_cache` point under `<state>/cache/<run>`, the owner's caches are not named and not bound writable, and `--gc` removes the directory even when its files are read-only

#### Scenario: Weakened pre-commit config
- **WHEN** the PR removes a hook from `.pre-commit-config.yaml` and that hook fails on its commits
- **THEN** `pre-commit` receives a copy of the default branch's file with `-c`, the hook runs and the gate fails

#### Scenario: Head moves during the checks
- **WHEN** the PR head, or the worktree HEAD after a check committed, differs from the commit the checks started at
- **THEN** the gate fails, no `pr` is recorded and the comment names the commits

#### Scenario: Planted git config
- **WHEN** the engineer leaves `core.fsmonitor` in the clone's config
- **THEN** the gate fails before any check, naming the entry, and no program of the entry ever ran for the dispatcher

#### Scenario: No declared checks
- **WHEN** the run has no declared checks
- **THEN** only the comment check runs and the record says `no declared checks`


### Requirement: Engineer runs in a sandbox
The engineer SHALL run with Claude Code's Bash sandbox turned on and shall not start when no sandbox works, unless the owner config sets `allow_unsandboxed_checks`.

#### Scenario: Sandbox settings
- **WHEN** a sandbox works and an engineer starts
- **THEN** the per-run settings set `sandbox.enabled` and `sandbox.failIfUnavailable` to true and `sandbox.allowUnsandboxedCommands` and `sandbox.autoAllowBashIfSandboxed` to false, `denyRead` lists each credential file and directory (and `/mnt` on WSL2), `allowRead` holds `~/.config/gh` and `~/.config/git`, the network allows the git host and the package registries, `Read` deny rules cover the same paths (for `~/.config` and `~/.claude` one rule per existing child, minus `allowRead` and the owner grants, because a deny rule beats an allow rule), and the record says `sandbox.engineer` is `claude`

#### Scenario: Owner extends the sandbox
- **WHEN** the owner config sets `eng_sandbox_domains` and `eng_sandbox_allow_read`
- **THEN** the domains join the network allowlist, an exact read grant leaves `denyRead` and the `Read` deny rules, and a grant under a hidden directory keeps the directory hidden and only its siblings get `Read` deny rules

#### Scenario: Git files the sandbox protects
- **WHEN** an engineer starts in a worktree
- **THEN** the shared `.git/config`, `.git/hooks` and the worktree's `config.worktree` are in `denyWrite` while the shared git directory is in `allowWrite`

#### Scenario: Per-run caches for the engineer
- **WHEN** the engineer starts sandboxed
- **THEN** its Go, npm, uv, pip, cargo, pre-commit and XDG cache variables point under `<state>/cache/<run>`, the owner's caches are not named, and `HOME` is the owner's

#### Scenario: Engineer without a sandbox
- **WHEN** no sandbox works for the engineer (no `bwrap` or no `socat` on Linux, no working `sandbox-exec` on macOS) and `allow_unsandboxed_checks` is not set
- **THEN** no worktree is created and no engineer starts, the run ends `blocked` with a reason that starts `no sandbox for the engineer`, and the issue has `needs-human`

#### Scenario: Engineer opt-in
- **WHEN** no sandbox works and the owner config sets `allow_unsandboxed_checks`
- **THEN** the engineer starts, its settings have no `sandbox` block, the record says `sandbox.engineer` is `none`, the `Read` deny rules stay, and the log says why

### Requirement: Built-in comment check
The proof gate SHALL always run the fleet comment checker (`scripts/check-comments.sh` and `scripts/comment-scan.awk` of `nathan-iel-tran/.github`) at the commit this repo's `.github/workflows/comment-check.yml` pins, against the default branch ref and the worktree HEAD, as the check named `comments`. The files SHALL be fetched with `gh api` at that commit, cached under `$TEAM_STATE_DIR/comment-check/<commit>/` and reused. A repo's `.claude/team.json` SHALL NOT be able to disable it or give it patterns, and a check named `comments` in `team.json` SHALL be rejected. A fetch failure SHALL fail the gate with the error and never pass it.

#### Scenario: Narration comment
- **WHEN** the PR adds the line `# loop over the files` to a shell script
- **THEN** the `comments` check fails and the PR comment quotes its `::error` line

#### Scenario: Allowed comments
- **WHEN** the PR adds a license header and `# shellcheck disable=SC2016 jq program` style suppression with a reason
- **THEN** the `comments` check passes

#### Scenario: Cannot disable
- **WHEN** `.claude/team.json` declares a check named `comments`
- **THEN** the run fails with `invalid .claude/team.json:`

#### Scenario: Fetch fails
- **WHEN** `gh api` cannot fetch the checker and no cached copy exists
- **THEN** the gate fails with the error text and the run is `blocked`

### Requirement: Status shows checks and denials
`bin/team-status` SHALL show, from the run records alone and without `gh` or `claude`, `denied=<n>` on a run with denials and `checks=<status>` on a run with a gate result in its count column, and SHALL follow the run lines with up to five `denied` lines naming the run and its denied tool calls. `--json` SHALL carry the fields unchanged.

#### Scenario: Run with a gate result and denials
- **WHEN** a record has `checks.status` `passed` and two denials
- **THEN** its line shows `checks=passed denied=2` and a `denied` line lists both

#### Scenario: Plain run
- **WHEN** a record has neither field
- **THEN** its line is unchanged

#### Scenario: an engineer rewrites local git state
- **WHEN** an engineer commits a widened `.claude/team.json`, moves `refs/remotes/origin/HEAD` or `refs/dnw/default`, runs `git replace` on the blob or the commit, repoints `remote.origin.url` and rewrites or deletes any file under the state directory
- **THEN** the next resume and the next run SHALL still read `.claude/team.json` from GitHub at the default branch head, base new worktrees on that exact commit, and record nothing from local state

#### Scenario: an engineer plants alternates and a ref command
- **WHEN** an engineer writes `objects/info/alternates`, sets `core.alternateRefsCommand`, adds an include or any other local config key outside the allowlist, or creates `info/grafts`
- **THEN** the next resume and run SHALL fail with the entries named, before any dispatcher git command that talks to a remote, and the planted command SHALL not run

#### Scenario: a tag is named like the default branch
- **WHEN** a tag with the name of the default branch exists on the remote
- **THEN** the dispatcher SHALL still resolve the head of the branch, by the qualified ref `heads/<branch>`
