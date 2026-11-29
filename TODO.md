# TODO

- [ ] Re-merge the `hooks` block of `claude/settings.example.json` into `~/.claude/settings.json` so `edit-accumulator` is wired and the Stop timeout is 240 s (`dnw-doctor` flags the missing hook).
- [ ] `stop-typecheck`: compare findings as a multiset so a second identical new error in a file is counted (today set comparison lets it through).
- [ ] `rules-gate`: support `prompt` (UserPromptSubmit) and `stop` events, then wire them in `claude/settings.example.json`.
- [ ] `rules-gate`: support the hookify plugin's `conditions` list (field, operator, pattern) for multi-condition rules.
- [ ] `rules-gate`: log each match through the shared guard-decision log helper once feat-24 lands.
