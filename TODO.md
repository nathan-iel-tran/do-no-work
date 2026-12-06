# TODO

- [ ] Re-merge the `hooks` block of `claude/settings.example.json` into `~/.claude/settings.json` so `edit-accumulator` is wired, the Stop timeout is 240 s and flip-todo-on-merge gets the hook JSON (no `jq` wrapper) (`dnw-doctor` flags the missing hook).
- [ ] `stop-typecheck`: compare findings as a multiset so a second identical new error in a file is counted (today set comparison lets it through).
- [ ] Rotate or cap `~/.claude/guard-log.jsonl` (see feat-24)
- [ ] Owner: drop the test-polluted entries (empty `cwd_repo`, from before fix-20) from `~/.claude/guard-log.jsonl` before tuning rules with `dnw-guard-stats`
- [ ] Log the `openspec-autonomy` allow path if allow-rate data turns out useful
- [ ] Add `dnw-doctor` warning when a hook is installed without `guard-log.sh` beside it
- [ ] Use `dnw-guard-stats` output to tune the noisiest ask rules
- [ ] `rules-gate`: support `prompt` (UserPromptSubmit) and `stop` events, then wire them in `claude/settings.example.json`.
- [ ] `rules-gate`: support the hookify plugin's `conditions` list (field, operator, pattern) for multi-condition rules.
- [ ] `rules-gate`: log each match through the shared guard-decision log helper once feat-24 lands.
