## Why
On GitHub-hosted runners the claude-review reviewer reports `$RUNNER_TEMP/pr-body.md` "does not exist" on every run (PR #50, runs 46369372495 and 46369231367), so every PR there BLOCKs on proof. The step wrote the file and the path in the prompt matched. `claude-code-action` v1.0.290 passes no `--add-dir`, so the reviewer's `Read` only sees the job's working directory (the workspace); `RUNNER_TEMP` is outside it. Self-hosted runners did not show it.

## What Changes
- The "Save PR body" step writes the body to `.claude-review-input/pr-body.md` inside the workspace (directory created by the step, never committed), and the prompt names that path.
- The body is still passed via `env`, never interpolated into the prompt, and still described as untrusted data.

## Non-goals
- No change to `allowedTools`/`disallowedTools`, no `--add-dir`.
- No change to callers; they pick this up when their pin is bumped.

## Impact
- Specs: `pr-tooling` "Reusable review workflow" modified.
- Code: `.github/workflows/claude-review.yml`, `tests/claude_review_prompt_test.sh`, `changelog.d/fix-24.md`.
