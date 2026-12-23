## Why
The skill said "push, open PR, report" and reviewed only after the PR existed, against the 19 Dec rule (review the local commit before pushing, so CI runs once) and the 23 Dec rule (agents loop until done and report once). Agents reported mid-loop because a foreground Bash call is capped at 10 minutes while `ci-wait` defaults to 1200 s.

## What Changes
- Autobuild builder rules: plan then test-first; before pushing run targeted suites, `pr-size local` and an independent reviewer in parallel; push after review passes; wait for CI in the background and loop until green; report once.
- Main session: final-head independent review, then `bin/review-pass` (once feat-59 lands), then label, merge, `dnw-apply`; never two PRs on the same files at once.
- `bin/ci-wait` header documents the foreground cap and the background pattern. Behaviour unchanged.

## Impact
- Spec: `autobuild-skill` (added requirement).
- Files: `claude/skills/autobuild/SKILL.md`, `bin/ci-wait`, `changelog.d/docs-9.md`.
