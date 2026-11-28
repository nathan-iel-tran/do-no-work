## Why
CLAUDE.md says pre-commit hooks (gitleaks, commit-msg) are installed wherever a repo has `.pre-commit-config.yaml`, but five primary checkouts have a config and empty `.git/hooks`. `block-secrets` and `auto-ff-pull` are listed as enforcement yet live only in `~/.claude/hooks/`, with no tests or history. `stop-gate` blocks on the user's own uncommitted edits when the session changed nothing (a read-only `git fetch` in a repo with a dirty TODO.md ran pytest and blocked). `post-pr-create` told an agent "no CI review" on a repo that has `claude-review`, because it looked at the hook cwd instead of the PR's repo.

## What Changes
- New `precommit-install` SessionStart hook: when the repo has `.pre-commit-config.yaml`, `origin` is owned by a trusted owner and a hook type from `default_install_hook_types` (default `pre-commit`) is missing from `$(git rev-parse --git-common-dir)/hooks`, run `pre-commit install --install-hooks` with a timeout and report in `additionalContext`. Say so when `pre-commit` is not on PATH. Silent and fast when nothing is missing.
- Move `block-secrets.sh` and `auto-ff-pull.sh` into `claude/hooks/` with tests and wire them in the settings example.
- `stop-gate` gains a `--baseline` mode, wired as a PreToolUse hook. It records the tree fingerprint per repo root on the session's first tool call there. At Stop, a tree identical to its baseline is skipped.
- `post-pr-create` takes the repo from the PR URL. It reads workflows locally when the hook cwd is that repo, otherwise from GitHub at the PR head, and says the review path is unknown rather than "no CI review" when it cannot tell.

## Impact
- Specs: `agent-guardrails` (four requirements added).
- Code: `claude/hooks/precommit-install.sh`, `block-secrets.sh`, `auto-ff-pull.sh`, `stop-gate.sh`, `post-pr-create.sh`, `claude/settings.example.json`.
- Tests: new `tests/precommit_install_test.sh`, `tests/block_secrets_test.sh`, `tests/auto_ff_pull_test.sh`; `tests/research_hooks_test.sh`, `tests/hooks_test.sh`.
- Docs: `docs/hooks.md`, `docs/REFERENCE.md`, `changelog.d`.
- Users re-merge the `hooks` block of the settings example by hand; `dnw-doctor` flags the new commands.
