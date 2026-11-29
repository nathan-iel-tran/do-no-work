## MODIFIED Requirements

### Requirement: Stop gate
`stop-gate` (Stop) SHALL allow the stop silently when the working directory is not in a git repo, when the work tree is clean, or when no check command is selected. Otherwise it SHALL run the selected command through `bash -c` with a timeout of `CLAUDE_STOP_GATE_TIMEOUT` seconds (default 120) when a `timeout` or `gtimeout` binary exists and block the stop with `{"decision":"block","reason":...}` when it fails, the reason naming the command and exit code and carrying at most the first 40 lines of output (and `timed out after <N>s` first on exit 124). The command SHALL be chosen in order: `CLAUDE_STOP_GATE_CMD`; the first line of `.claude/stop-gate`; auto-detect, which takes the first of `go.mod` (`go vet ./... && go test ./...`), a `package.json` with a `test` script (`npm test --silent`), and `pytest.ini` or pytest in `pyproject.toml` (`python3 -m pytest -q -x`) that applies, followed by `openspec validate --strict --all` when `openspec/config.yaml` exists and the `openspec` CLI is installed. The last two sources are repo-defined and SHALL run only when `origin` is a GitHub URL owned by a user or organisation listed in `CLAUDE_STOP_GATE_OWNERS`. When the stop hook is already active and the failure output is identical to the previous failure in the same session, it SHALL allow the stop with a `systemMessage` saying so; a different failure SHALL block again.

In a trusted repo (same owner rule) it SHALL also check the files recorded by `edit-accumulator` for the session, even when no check command is selected. For edited `.ts`, `.tsx`, `.mts` and `.cts` files it SHALL run `tsc --noEmit -p <dir>` once per distinct nearest `tsconfig.json`, using the nearest `node_modules/.bin/tsc` at or above that directory. For edited `.py` files it SHALL run `ruff check` once per distinct nearest `pyproject.toml` with a `[tool.ruff` section, `ruff.toml` or `.ruff.toml`. Only findings in edited files that are absent from the same check run on `HEAD` (compared without line and column numbers) SHALL block, with the reason naming the tool and carrying at most 40 lines. A missing `tsc` or `ruff` SHALL skip that check with one stderr note and not block. A `tsc` that crashes (exit above 2, or non-zero without an `error TS` line) SHALL be reported in the stop's `systemMessage` and not block; a crashed `HEAD` run SHALL leave the baseline empty. `tsc` SHALL write its build info only to a temp directory, never into the repo. The check SHALL have its own timeout `CLAUDE_STOP_TYPECHECK_TIMEOUT` (default 90 s) that kills the whole process group, and the example Stop timeout SHALL cover both limits. Entries under the checked repo SHALL be dropped, and other repos' entries kept, when the stop is allowed after a clean run or on a clean tree, and a tree matching the session baseline SHALL skip the check as before.

#### Scenario: Gate outcomes
- **WHEN** the tree is dirty and `CLAUDE_STOP_GATE_CMD` is `true`, or the tree is clean and it is `false`, or the directory is not a git repo
- **THEN** the stop is allowed with no output

#### Scenario: Failing check
- **WHEN** the tree is dirty and `CLAUDE_STOP_GATE_CMD` is `echo boom; false`
- **THEN** the hook blocks, and the reason contains `boom`

#### Scenario: Same failure twice
- **WHEN** the hook is invoked again with `stop_hook_active` true and the same failure output
- **THEN** it allows the stop; a different failure output blocks again

#### Scenario: Untrusted repo
- **WHEN** `.claude/stop-gate` exists but `origin` is not owned by anyone in `CLAUDE_STOP_GATE_OWNERS`
- **THEN** the file's command is not run

#### Scenario: Timeout and clipping
- **WHEN** the check outlives `CLAUDE_STOP_GATE_TIMEOUT`, or prints more than 40 lines before failing
- **THEN** the reason says `timed out after <N>s`, or holds only the first 40 lines of output


#### Scenario: New type error in an edited file
- **WHEN** the session edited `src/a.ts` and `tsc --noEmit` reports an error in it that `HEAD` does not have
- **THEN** the hook blocks with a reason naming `tsc` and the error

#### Scenario: Pre-existing or unedited findings
- **WHEN** the only tsc or ruff findings are already present at `HEAD`, or are in files the session did not edit
- **THEN** the stop is allowed

#### Scenario: Tool missing
- **WHEN** an edited `.ts` file has no `node_modules/.bin/tsc` above it, or an edited `.py` file's repo configures ruff but `ruff` is not on PATH
- **THEN** that check is skipped with one stderr note and the stop is allowed

### Requirement: Edit accumulator
`edit-accumulator` (PostToolUse on `Write`, `Edit` and `MultiEdit`) SHALL append the edited `tool_input.file_path`, made absolute against the hook's `cwd`, to `claude-edited-<session_id>` in `$XDG_RUNTIME_DIR`, or in `${TMPDIR:-/tmp}/claude-<uid>` created mode 700 when unset (never through a symlink), once per path. It SHALL print nothing and exit 0 for every input, including one with no `file_path`.

#### Scenario: Recorded once
- **WHEN** the same file is edited twice in a session and another file once
- **THEN** the session's file holds two lines

#### Scenario: Sessions are separate
- **WHEN** two sessions edit files
- **THEN** each session's file holds only its own paths

### Requirement: Settings example wiring
`claude/settings.example.json` SHALL wire `autonomy-gate`, `gate-self-merge` and `openspec-autonomy` under `PreToolUse` for `Bash`, `protect-lint-config` under `PreToolUse` for `Edit|Write|MultiEdit`, `autonomy-toggle` under `UserPromptSubmit`, `go-check` and `edit-accumulator` under `PostToolUse` for `Write|Edit|MultiEdit`, and `stop-gate` under `Stop`. It SHALL carry `permissions.deny` entries for `rm`, `sudo`, `git push origin main`, `git push origin master`, `git push --force`, `gh pr merge --admin`, `Edit` of `~/.claude/settings.json` and `~/.claude/settings.local.json`, and `Edit` and `Write` of `~/.claude/autonomy-level`, `~/.claude/hooks/**` and `~/Github/do-no-work/claude/hooks/**`. `dnw-doctor` compares a user's settings against this file.

#### Scenario: Doctor against its own example
- **WHEN** a user's settings are a copy of `claude/settings.example.json`
- **THEN** `dnw-doctor` reports no missing hook or deny rule
