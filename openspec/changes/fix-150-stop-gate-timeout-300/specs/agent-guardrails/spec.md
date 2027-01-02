## MODIFIED Requirements

### Requirement: Stop gate
`stop-gate` (Stop) SHALL allow the stop silently when the working directory is not in a git repo, when the work tree is clean, or when no check command is selected. Otherwise it SHALL run the selected command through `bash -c` with a timeout of `CLAUDE_STOP_GATE_TIMEOUT` seconds (default 300) when a `timeout` or `gtimeout` binary exists and block the stop with `{"decision":"block","reason":...}` when it fails, the reason naming the command and exit code and carrying at most the first 40 lines of output (and `timed out after <N>s` first on exit 124). The command SHALL be chosen in order: `CLAUDE_STOP_GATE_CMD`; the first line of `.claude/stop-gate`; auto-detect, which takes the first of `go.mod` (`go vet ./... && go test ./...`), a `package.json` with a `test` script (`npm test --silent`), a `uv.lock` with pytest in `pyproject.toml` and the `uv` CLI installed (`uv run --frozen pytest -q -x`), and `pytest.ini` or pytest in `pyproject.toml` (`python3 -m pytest -q -x`) that applies, followed by `openspec validate --strict --all` when `openspec/config.yaml` exists and the `openspec` CLI is installed. The last two sources are repo-defined and SHALL run only when `origin` is a GitHub URL owned by a user or organisation listed in `CLAUDE_STOP_GATE_OWNERS`. When the stop hook is already active and the failure output is identical to the previous failure in the same session, it SHALL allow the stop with a `systemMessage` saying so; a different failure SHALL block again. After a passing run it SHALL store, per session, a fingerprint of the selected command, the HEAD commit, the `git diff HEAD` output and the names and content checksums of untracked, non-ignored files; when a later stop in the same session computes the same fingerprint it SHALL allow the stop without running the check. A failing or timed-out run SHALL NOT be stored as passing.

In a trusted repo (same owner rule) it SHALL also check the files recorded by `edit-accumulator` for the session, even when no check command is selected. For edited `.ts`, `.tsx`, `.mts` and `.cts` files it SHALL run `tsc --noEmit -p <dir>` once per distinct nearest `tsconfig.json`, using the nearest `node_modules/.bin/tsc` at or above that directory. For edited `.py` files it SHALL run `ruff check` once per distinct nearest `pyproject.toml` with a `[tool.ruff` section, `ruff.toml` or `.ruff.toml`. Only findings in edited files that are absent from the same check run on `HEAD` (compared without line and column numbers) SHALL block, with the reason naming the tool and carrying at most 40 lines. A missing `tsc` or `ruff` SHALL skip that check with one stderr note and not block. A `tsc` that crashes (exit above 2, or non-zero without an `error TS` line) SHALL be reported in the stop's `systemMessage` and not block; a crashed `HEAD` run SHALL leave the baseline empty. `tsc` SHALL write its build info only to a temp directory, never into the repo. The check SHALL have its own timeout `CLAUDE_STOP_TYPECHECK_TIMEOUT` (default 90 s) that kills the whole process group, and the Stop hook's own `timeout` in the user's settings caps the effective limit, so it SHALL be at least the sum of both limits. Entries under the checked repo SHALL be dropped, and other repos' entries kept, when the stop is allowed after a clean run or on a clean tree, and a tree matching the session baseline SHALL skip the check as before.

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

#### Scenario: uv project runs pytest through uv
- **WHEN** the repo has `uv.lock`, pytest in `pyproject.toml`, and `uv` is installed
- **THEN** the auto-detected command is `uv run --frozen pytest -q -x`, not `python3 -m pytest`

#### Scenario: New type error in an edited file
- **WHEN** the session edited `src/a.ts` and `tsc --noEmit` reports an error in it that `HEAD` does not have
- **THEN** the hook blocks with a reason naming `tsc` and the error

#### Scenario: Pre-existing or unedited findings
- **WHEN** the only tsc or ruff findings are already present at `HEAD`, or are in files the session did not edit
- **THEN** the stop is allowed

#### Scenario: Tool missing
- **WHEN** an edited `.ts` file has no `node_modules/.bin/tsc` above it, or an edited `.py` file's repo configures ruff but `ruff` is not on PATH
- **THEN** that check is skipped with one stderr note and the stop is allowed

#### Scenario: Unchanged tree after a pass
- **WHEN** the check passes, and the hook runs again with the working tree unchanged
- **THEN** the second run allows the stop and the check command is not run again

#### Scenario: Changed tree reruns
- **WHEN** the check passed, and then a tracked file is edited or an untracked file is added or edited
- **THEN** the next stop runs the check again

#### Scenario: Failure not remembered
- **WHEN** the check fails and the hook runs again with the tree unchanged and `stop_hook_active` false
- **THEN** the check runs again and the stop is blocked again
