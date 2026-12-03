# TODO

- [ ] `claude-review` (feat-29 follow-up): the OAuth token is still in the model process's environment (`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` does not hide it in claude-code-action v1.0.290 and needs bubblewrap and socat); ask for or build an action change that keeps it out, deny credential files outside the workspace by path for the `Read` tool, and use an ephemeral runner or a per-job container for self-hosted fleet runners so a model's Bash cannot leave anything behind; credit a `Read` of a saved `git diff` result (tool-results file) as diff coverage.
- [ ] Add `edited` to each fleet repo's `pull_request` types in `.github/workflows/review.yml` (re-render from `examples/claude-review-caller.yml`) so retargeting a PR, or editing its title or body, drops `REVIEWED`; until then a retarget keeps the label.
- [ ] `claude-review`: lines longer than 2000 characters are cut by the Read tool, so a Read credits them in full; require the diff for any changed line over 2000 characters.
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
