## Why
Builder PRs summarised their Proof ("lint clean") while the pasted output showed otherwise, or ran a tool from a different path than CI. The CI reviewer blocks on any mismatch, so the loop stalled on PRs whose code was fine (the-factory #197, 7 Dec 2026).

## What Changes
- Autobuild's builder rules require raw Proof: for every tool the summary names, the command, its full output and its exit code; the summary claims only what that output shows, notes counts that differ under root (CI runs as root), and resolves tool paths first.

## Impact
- Spec: `autobuild-skill` (added requirement).
- Files: `claude/skills/autobuild/SKILL.md`, `changelog.d/docs-8.md`.
