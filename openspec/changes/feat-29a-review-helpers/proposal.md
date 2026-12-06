## Why
feat-29a. The policy workflow of feat-29 (change `feat-29-review-policy-in-code`) runs the reviewer's scripts from `tools-ref`, which is `main`. Its model job calls `claude-review-inputs.sh` and `claude-review-collect.sh`, which `main` does not have yet, so the review of that PR fails before the model starts (the same bootstrap gap fix-32a and fix-32b closed for the diff wrapper). The helpers land first, with no workflow change, so the current reviewer reviews them normally and the policy PR's own review can run.

## What Changes
- New `scripts/claude-review-inputs.sh`: writes the PR title, body and commit messages to fenced files for the reviewer, recreating the output directory so a committed symlink is never written through.
- New `scripts/claude-review-collect.sh`: turns the model job's output into a redacted `structured-output.json` and an `execution-facts.json` computed from the action's execution file; the raw log is never kept.
- New `scripts/claude-review-lib/`: `git.sh` (the isolated git runner, moved out of `claude-review-show.sh` unchanged), `ledger.sh` (`exec_log_analyze`), `exec-log.jq`, `diff-parse.jq` and `redact.jq`.
- `scripts/claude-review-show.sh` runs git through `cr_git_isolated` from `lib/git.sh`: same flags and environment, so its existing requirement and tests still hold; its test gains cases (pathspec-like and space-containing paths, commit messages that cannot start a diff header, no mode).
- `tests/claude_review_fixture.sh` (shared throwaway repos and execution logs), `tests/claude_review_inputs_test.sh`, `tests/claude_review_collect_test.sh`, `tests/help_flags_test.sh`.
- Docs: `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-34.md`.

## Non-goals
- No change to `claude-review.yml`, `review.yml`, any caller, the verdict script or the reviewer's allowed tools. Nothing calls the new scripts until feat-29 lands.
- No policy, tier, ledger decision or verdict logic: those stay in feat-29, which builds on these files.

## Impact
- Touches no guard hook and no deny rule. Nothing becomes newly possible for an agent: the scripts are not wired to anything.
- An installed machine needs nothing beyond `dnw-apply`: the scripts are repo-only and are not installed.
- Specs: `pr-tooling` gains "Review input files" and "Review findings collection".
- Code: `scripts/claude-review-inputs.sh`, `scripts/claude-review-collect.sh`, `scripts/claude-review-lib/`, `scripts/claude-review-show.sh`, the tests above, docs, `changelog.d/feat-34.md`.
