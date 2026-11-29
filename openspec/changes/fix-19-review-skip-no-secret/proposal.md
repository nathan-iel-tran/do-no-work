## Why
Dependabot PRs run with Dependabot's secret store, so `CLAUDE_CODE_OAUTH_TOKEN` is empty. The reusable review only skips fork PRs, so on every Dependabot PR it calls `claude-code-action`, which fails ("Workflow initiated by non-human actor: dependabot"). Every Dependabot PR across the fleet shows a red `claude-review / review` that says nothing about the change.

## What Changes
- After the label reset and the draft skip, the gate step skips the review with a notice when `CLAUDE_CODE_OAUTH_TOKEN` is empty. REVIEWED stays a human decision for those PRs, the same as forks.
- The label reset still runs first, so a new Dependabot push still clears an earlier human REVIEWED.

## Non-goals
- No Claude review of bot PRs (no `allowed_bots`, no Dependabot secret).
- No change to callers; they pick this up when their pin is bumped.

## Impact
- Touches no guard hook and no deny rule.
- Specs: `pr-tooling` "Reusable review workflow" modified.
- Code: `.github/workflows/claude-review.yml`, `tests/claude_review_prompt_test.sh`, `docs/operations.md`, `changelog.d/fix-19.md`.
