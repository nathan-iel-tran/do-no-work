# TODO

- [ ] Rotate or cap `~/.claude/guard-log.jsonl` (see feat-24)
- [ ] Log the `openspec-autonomy` allow path if allow-rate data turns out useful
- [ ] Add `dnw-doctor` warning when a hook is installed without `guard-log.sh` beside it
- [ ] Use `dnw-guard-stats` output to tune the noisiest ask rules
- [ ] `rules-gate`: support `prompt` (UserPromptSubmit) and `stop` events, then wire them in `claude/settings.example.json`.
- [ ] `rules-gate`: support the hookify plugin's `conditions` list (field, operator, pattern) for multi-condition rules.
- [ ] `rules-gate`: log each match through the shared guard-decision log helper once feat-24 lands.
