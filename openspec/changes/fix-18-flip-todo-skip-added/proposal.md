## Why
`flip-todo-on-merge.sh` runs after `gh pr merge N` and ticks every open `- [ ]` line in the repo's `TODO.md` that carries the PR's change ID. Feature PRs routinely add follow-up TODO lines carrying their own ID, so merging the PR immediately ticks its own unfinished follow-ups, as an uncommitted edit in whatever worktree the merge ran from. This hit 6 PRs in one repo and one false tick reached main.

## What Changes
- The script reads the PR's diff (`gh pr diff N`) and collects the `- [ ]` lines the PR added to `TODO.md`. A line whose text (checkbox ignored) matches an added line is never ticked.
- If the diff cannot be read, nothing is ticked, the reason is logged and the script exits 0. It never falls back to ticking everything.
- Portability: the `grep -oP` ID extraction is replaced with POSIX ERE and shell matching, and PR JSON is parsed with `jq` instead of `python3`.
- A spec for the behaviour is added (skills are not yet specified).

## Non-goals
- No commit, no label, no change to the hook wiring in `claude/settings.example.json`.
- No change to how change IDs are derived from the PR title and branch.
- No attempt to tell apart two identical lines where one pre-existed and one was added.

## Impact
- Touches no guard hook and no deny rule. An agent can do nothing afterwards that it could not before.
- Specs: new capability `backlog-flip-todo`.
- Code: `claude/skills/backlog/flip-todo-on-merge.sh`, `tests/flip_todo_test.sh`, `docs/hooks.md`, `claude/skills/backlog/hook-install.md`, `changelog.d/fix-18.md`.
- Installed machines need only `dnw-apply`.
