## ADDED Requirements

### Requirement: Gate fast path and single process
`autonomy-gate` SHALL make no decision, without starting any process, when the payload is under 20000 bytes, the dial file is absent or readable, and the JSON-escaped command contains none of: `push`, `merge`, `api`, `graphql`, `update-ref`, `commit`, `verify`, `hookspath`, `SKIP=`, `HUSKY=`, `GIT_CONFIG`, `alias`, `claude`, `autonomy-level` (case-insensitive, with backslash-newline continuations joined and quotes and backslashes removed), `$'`, `\u` or `\/`. Otherwise it SHALL run one python process, `autonomy_gate.py`, that strips data heredocs, runs the tamper scan, reads the dial and asks `push-guard.py` for the verdict, with decisions and reasons identical to those described by the other requirements. `push-guard.py` SHALL keep its `--strip` and `--less` command-line forms, which `gate-self-merge` uses. Missing `jq` or `python3` SHALL be answered with `ask`.

#### Scenario: Plain command
- **WHEN** the command is `git status` or `ls -la`
- **THEN** no decision is made and no python process runs

#### Scenario: Large payload
- **WHEN** the command is a 100 KB `git commit` heredoc followed by `git push origin main`
- **THEN** the answer is `deny`, reached in under 2 seconds

#### Scenario: Continuation splits a keyword
- **WHEN** the command is `rm ~/.cl\` then a newline then `aude/hooks/x`
- **THEN** the python process runs and the answer is `ask`

#### Scenario: Escapes hide keywords
- **WHEN** the JSON text spells a keyword with a `\u` escape
- **THEN** the python process runs and decides on the decoded command

### Requirement: Heredoc inside command substitution
A heredoc operator inside `$(...)` that is itself inside double quotes SHALL open a heredoc like any other, so `git commit -m "$(cat <<'EOF' ... EOF)"` has its body treated as data. A `<<` inside plain double quotes, single quotes, a comment or `$((...))` arithmetic SHALL NOT open one, and a body with no terminator SHALL stay visible to the guards. Command substitutions in an unquoted body, and bodies fed to a shell, SHALL still be checked.

#### Scenario: Commit message mentions a bypass
- **WHEN** the command is `git commit -m "$(cat <<'EOF'` with a body that mentions `--no-verify` and `git push origin main`, closed by `EOF` and `)"`
- **THEN** no decision is made

#### Scenario: Real commands around the heredoc
- **WHEN** such a commit carries `--no-verify`, is followed by `&& git push origin main`, or its unquoted body holds `$(git push origin main)`
- **THEN** the answer is `deny`

#### Scenario: Fake markers
- **WHEN** a `<<EOF` appears inside plain double quotes, after `$(...)` in a quoted string, or inside `$((...))`, and a push to `main` follows on the next line
- **THEN** the answer is `deny`

### Requirement: Secret guard
`block-secrets` (PreToolUse on `Bash|Write|Edit|MultiEdit|NotebookEdit|mcp__.*`, wired with `onFailure` `block`) SHALL answer `deny` when any string in `tool_input` matches a credential pattern (AWS access key ID, GitHub token, Anthropic API key, OpenAI API key, Slack token, Stripe live key, Google API key, private key block, `Authorization` bearer, bot or token header, JWT) and the match is not a placeholder (a run of `x`, `...`, `EXAMPLE`, `example`, `placeholder`, `your_`, `<name>`, ten zeros, four asterisks). The reason SHALL name the kind of secret and SHALL NOT contain its value. Otherwise it SHALL make no decision. It SHALL answer `deny` when `jq` is missing, the input is not valid JSON or has no `tool_input` object, or the hook fails unexpectedly. Patterns SHALL hold no personal data.

#### Scenario: Literal credential
- **WHEN** a Bash command or a Write body contains a GitHub token, or one sits in a later field of a nested edit list
- **THEN** the answer is `deny`, and the reason names `GitHub token` and not the token

#### Scenario: Placeholder or ordinary text
- **WHEN** the input holds `AKIA` followed by sixteen `X`, a key containing `EXAMPLE`, or no token-shaped text
- **THEN** no decision is made

#### Scenario: Fails closed
- **WHEN** `jq` is not on `PATH`, or the stdin is not JSON
- **THEN** the answer is `deny`

### Requirement: Settings example hook options
`claude/settings.example.json` SHALL wire `block-secrets` under `PreToolUse` with the matcher and `onFailure` above, and SHALL run the merge-TODO flip under `PostToolUse` on `Bash` with `if` `Bash(gh pr merge:*)`, extracting the PR number with `sed -nE` and no `grep -P`. `tests/portability_test.sh` SHALL fail when `grep -P` or `grep -oP` appears in the example.

#### Scenario: Wiring read back
- **WHEN** the example is read
- **THEN** the `block-secrets` entry has `onFailure` `block`, the merge-TODO entry has the `gh pr merge` `if`, and the portability suite passes
