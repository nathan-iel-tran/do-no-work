## MODIFIED Requirements

### Requirement: Stop gate
`stop-gate` (Stop) SHALL allow the stop silently when the working directory is not in a git repo, when the work tree is clean, or when no check command is selected. Otherwise it SHALL run the selected command through `bash -c` with a timeout of `CLAUDE_STOP_GATE_TIMEOUT` seconds (default 120) when a `timeout` or `gtimeout` binary exists and block the stop with `{"decision":"block","reason":...}` when it fails, the reason naming the command and exit code and carrying at most the first 40 lines of output (and `timed out after <N>s` first on exit 124). The command SHALL be chosen in order: `CLAUDE_STOP_GATE_CMD`; the first line of `.claude/stop-gate`; auto-detect, which takes the first of `go.mod` (`go vet ./... && go test ./...`), a `package.json` with a `test` script (`npm test --silent`), a `uv.lock` with pytest in `pyproject.toml` and the `uv` CLI installed (`uv run --frozen pytest -q -x`), and `pytest.ini` or pytest in `pyproject.toml` (`python3 -m pytest -q -x`) that applies, followed by `openspec validate --strict --all` when `openspec/config.yaml` exists and the `openspec` CLI is installed. The last two sources are repo-defined and SHALL run only when `origin` is a GitHub URL owned by a user or organisation listed in `CLAUDE_STOP_GATE_OWNERS`. When the stop hook is already active and the failure output is identical to the previous failure in the same session, it SHALL allow the stop with a `systemMessage` saying so; a different failure SHALL block again.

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
