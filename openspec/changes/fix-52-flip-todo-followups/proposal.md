## Why

fix-52 (Closes #122): `flip-todo-on-merge.sh` ticks every open `TODO.md` line that mentions the merged PR's change ID anywhere. After #92 (`[feat-48]`) merged it ticked `feat-48 follow-up:`, `feat-48 follow-ups (...)` and `feat-48 evidence:` lines the PR never did, and the same happened after an earlier feat-48 PR. The edit lands uncommitted in the owner's live checkout and blocks `dnw-apply` with "working tree not clean".

## What Changes

- A line is flipped only when its change ID is the leading tag: the first token after `- [ ]`. A line that merely mentions the ID later (`claude-review (feat-29 follow-up): ...`, `feat-46 follow-up (feat-47): ...`) is left alone.
- A leading-ID line whose next word is `follow-up`, `follow-ups` or `evidence` (case-insensitive, an optional `:` or `,` between) stays open and is reported as `Skipped (follow-up/evidence)` in the summary.
- The ID boundary is unchanged: `feat-169` still does not match `feat-1690`.
- Spec deltas MODIFY `Flip TODO on merge` (`backlog-flip-todo`, from fix-18) and `Merged TODO flip` (`session-hooks`, from flip-todo-no-fallback): both said "contains" or "mentioning" the ID.

## Non-goals

- No change to how change IDs are derived from the PR title and branch.
- No reading of the PR body for "closes" markers; the leading-tag rule is enough for the observed failures.
- No decoration handling: `[feat-52] x` or `**feat-52** x` no longer match. Missing a flip leaves the line open, the safe side.
- No commit, no label, no change to the hook wiring in `claude/settings.example.json`.

## Impact

- Touches no guard hook and no deny rule. An agent can do nothing afterwards that it could not before.
- Specs: `backlog-flip-todo` (added by fix-18) and `session-hooks` (flip-todo-no-fallback) each get one modified requirement. Both changes are unarchived, so archive them before fix-52.
- Code: `claude/skills/backlog/flip-todo-on-merge.sh`, `tests/flip_todo_test.sh`, `docs/hooks.md`, `claude/skills/backlog/hook-install.md`, `changelog.d/fix-52.md`, `TODO.md` (handoff follow-ups).
- Installed machines need only `dnw-apply`.
