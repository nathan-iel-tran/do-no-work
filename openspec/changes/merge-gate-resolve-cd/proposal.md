## Why

`gate-self-merge` asks on any `gh pr merge` command that contains `cd`, `pushd` or `git -C`, even when the PR is REVIEWED and green. The ban existed because `gh pr view` inside the hook would otherwise check the PR in the wrong repo. That prompts on a harmless, common command (`cd ~/Github/x && gh pr merge 29 --squash`), which the lenient-guard rule treats as a guard bug.

## What Changes

- The gate resolves the target repo itself instead of refusing: an explicit `-R`/`--repo` wins; otherwise a single `cd <dir>` before the merge, else the hook's `cwd`, is resolved to `owner/repo` from its GitHub `origin` remote.
- Every `gh` call in the hook passes `-R owner/repo`, so the hook's own working directory no longer matters.
- Still asks when the repo can't be resolved, when more than one `cd` precedes the merge, or on `pushd` without `-R`.
- `git -C` no longer forces a prompt; it doesn't change where `gh` looks.

## Impact

- Spec: `agent-guardrails` (Merge gate).
- Code: `claude/hooks/gate-self-merge.sh`, `tests/hooks_test.sh`, `docs/hooks.md`.
