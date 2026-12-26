## Why

chore-202. claude-code-action downloads and installs Claude Code (a 400 MB binary) at the start of every Claude step. On the self-hosted Linux review runners that took a median 16.4 s (10.7 to 37.8 s, n=12 review jobs, 23-26 Dec 2026), on about 93 review jobs in 6 days. The org runner image can carry the same build (the-factory chore-216), but the action only skips the install when the workflow passes `path_to_claude_code_executable`.

## What Changes

- New `scripts/claude-review-baked-claude.sh`: reads the Claude Code version the pinned action installs from the action's own downloaded source, and outputs `path=<BAKED_ROOT>/<version>/claude` only when the runner is linux-x64, that file exists and its sha256 equals the linux-x64 checksum in the release manifest for that version (the same check the official installer makes). Anything else outputs an empty path and the action installs as before. A checksum mismatch fails the step.
- Part 2, once part 1 is on `main` (the workflow runs the script from `tools-ref`, default `main`, so the script has to land first): `claude-review.yml`: the `analyze` and `second-analyze` jobs run it before their Claude step and pass the output as `path_to_claude_code_executable`. Hosted runners (do-no-work's own reviews) have no baked build and keep installing.

## Impact

- `scripts/claude-review-baked-claude.sh`, `.github/workflows/claude-review.yml`, `tests/claude_review_baked_claude_test.sh`, `tests/claude_review_workflow_test.sh`, `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/chore-202.md`.
- Callers pin a do-no-work SHA; they get this after `review-pin-bump`. No caller changes in this PR.
