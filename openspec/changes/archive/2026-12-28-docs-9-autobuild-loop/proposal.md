## Why
The skill said "push, open PR, report" and reviewed only after the PR existed, against the 19 Dec rule (review the local commit before pushing, so CI runs once) and the 23 Dec rule (agents loop until done and report once). Agents reported mid-loop because a foreground Bash call is capped at 10 minutes while `ci-wait` defaults to 1200 s.

## What Changes
- Autobuild builder rules: plan then test-first; before pushing run targeted suites, `pr-size local` and an independent reviewer in parallel; push after review passes; wait for CI in the background and loop until green; report once.
- Main session: final-head independent review, then, in do-no-work once feat-59 lands, `review-pass <owner/repo> <pr> <full-head-sha> <verdict-file>` with the reviewer's verbatim verdict, then merge and `dnw-apply`; never two PRs on the same files at once.
- Scout never picks overlapping features for parallel builds; builders get a plan check (and a design review for boundary work) before code; do-no-work docs-only PRs still get a final-head reviewer.
- `bin/ci-wait` header documents the foreground cap and the background pattern. Behaviour unchanged.

## Impact
- Spec: `autobuild-skill` (added requirement).
- Files: `claude/skills/autobuild/SKILL.md`, `bin/ci-wait`, `docs/scripts.md`, `PLAN.md`, `TODO.md`, `changelog.d/docs-11.md`.
- The change and branch are `docs-9`; the changelog fragment is `docs-11` because `docs-9.md` and `docs-10.md` were already taken on main.
