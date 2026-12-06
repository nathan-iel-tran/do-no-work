## Why
fix-34: the `flip-todo-on-merge` PostToolUse hook ticked TODO lines nobody merged. On 6 Dec it ran with no PR number, fell back to "the most recently merged PR" in the cwd repo (mac-mini-setup #68, setup-61) and ticked a freshly added TODO line that only mentioned `setup-61`. The settings wrapper drains the hook JSON with `jq` before calling the script, so the script never sees the command and also ignores `-R`, which points the lookup at the wrong repo's PR.

## What Changes
- `flip-todo-on-merge.sh` never guesses a PR: with no number from the argument or hook stdin it exits 0 and flips nothing.
- The script reads `-R`/`--repo` from the merge command and passes it to `gh`; when the named repo is not the cwd repo's `origin`, it flips nothing.
- `claude/settings.example.json` pipes the hook JSON straight to the script.
- `hook-install.md` and `docs/hooks.md` drop the fallback description.

## Impact
- Specs: `session-hooks` (merged TODO flip requirement added).
- Code: `claude/skills/backlog/flip-todo-on-merge.sh`, `claude/settings.example.json`, `tests/flip_todo_test.sh`, `tests/hooks_test.sh`, `claude/skills/backlog/hook-install.md`, `docs/hooks.md`, `changelog.d/fix-34.md`.
- Users re-merge the flip-todo command into `~/.claude/settings.json` by hand; the old wrapper keeps working without the fallback, but still loses `-R`.
