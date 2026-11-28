## Why
Implementation work belongs in a dedicated worktree: the primary checkout is where the owner edits live. Agents keep breaking this in two ways. They edit, stash, switch or commit inside a primary checkout (a branch switch carried an agent's edits onto the wrong branch; an orphaned agent ran `git stash` over the owner's work). And they spawn `isolation: "worktree"` agents from a primary checkout that is on a feature branch or commits behind `origin`, so the new worktree starts from a stale base (PRs opened 10 commits behind). Both are prose rules today; nothing enforces them.

## What Changes
- Add `claude/hooks/worktree-guard.sh` (PreToolUse, `Edit|Write|MultiEdit|Bash|Agent`).
  - Edit, Write or MultiEdit of a tracked file in a primary checkout under `~/Github` asks, naming the `git worktree add` command.
  - Bash `git stash|checkout|switch|reset|restore|commit` in a primary checkout with tracked changes asks.
  - Agent with `isolation: "worktree"` from a primary checkout that is off the default branch, or behind `origin/<default>` after a short fetch, is denied with the exact fix command.
- Repos listed in `push-main-allow.txt` (direct-to-main by design) are exempt. Linked worktrees never trigger the guard.
- Wire the hook in `claude/settings.example.json`.

## Impact
- Specs: `agent-guardrails` (worktree guard added, settings wiring extended).
- Code: `claude/hooks/worktree-guard.sh`, `claude/settings.example.json`, `tests/worktree_guard_test.sh`, `tests/hooks_test.sh` (wiring), `docs/hooks.md`, `docs/REFERENCE.md`, `docs/config.md`, `changelog.d/feat-21.md`.
- Users re-merge the `hooks` block of the settings example by hand; `dnw-doctor` flags the new command. Both installers already install every `claude/hooks/*.sh`.
