# TODO

- [ ] `claude-review` first live run (feat-29): confirm `execution_file` holds the SDK message array with `Read` and `Bash` tool calls, that `contents: read` is enough for the action in the `analyze` job, that a truncated Bash result carries a `[N lines truncated]` marker (the code assumes it cuts the middle), and that the action accepts the `--json-schema`; adjust `scripts/claude-review-lib/exec-log.jq` if not.
- [ ] `claude-review` phase 2: eval harness from reverts and fix PRs to baseline the check before changing it.
- [ ] `claude-review` phase 3: per-finding verifier on a different model, fingerprint dedupe, shadow mode first. Decide then whether a dropped out-of-diff `important` finding should escalate to `needs-human`.
- [ ] Re-export the workflow diagrams with the diagram-design plugin; feat-29 only edited the review label text (`REVIEWED by policy`) in the four `workflow*` files.
- [ ] After merge, `review-pin-bump` the fleet so callers get the new workflow; expect T2 PRs to need a human merge.
- [ ] Re-merge the `hooks` block of `claude/settings.example.json` into `~/.claude/settings.json` so `edit-accumulator` is wired and the Stop timeout is 240 s (`dnw-doctor` flags the missing hook).
- [ ] `stop-typecheck`: compare findings as a multiset so a second identical new error in a file is counted (today set comparison lets it through).
- [ ] Rotate or cap `~/.claude/guard-log.jsonl` (see feat-24)
- [ ] Owner: drop the test-polluted entries (empty `cwd_repo`, from before fix-20) from `~/.claude/guard-log.jsonl` before tuning rules with `dnw-guard-stats`
- [ ] Log the `openspec-autonomy` allow path if allow-rate data turns out useful
- [ ] Add `dnw-doctor` warning when a hook is installed without `guard-log.sh` beside it
- [ ] Use `dnw-guard-stats` output to tune the noisiest ask rules
- [ ] `rules-gate`: support `prompt` (UserPromptSubmit) and `stop` events, then wire them in `claude/settings.example.json`.
- [ ] `rules-gate`: support the hookify plugin's `conditions` list (field, operator, pattern) for multi-condition rules.
- [ ] `rules-gate`: log each match through the shared guard-decision log helper once feat-24 lands.
