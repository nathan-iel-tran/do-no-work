# TODO

- [ ] Re-merge the `hooks` block of `claude/settings.example.json` into `~/.claude/settings.json` so `edit-accumulator` is wired, the Stop timeout is 240 s and flip-todo-on-merge gets the hook JSON (no `jq` wrapper) (`dnw-doctor` flags the missing hook).
- [ ] `claude-review` (feat-29 follow-up): the OAuth token is still in the model process's environment (`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` does not hide it in claude-code-action v1.0.290 and needs bubblewrap and socat); ask for or build an action change that keeps it out, deny credential files outside the workspace by path for the `Read` tool, and use an ephemeral runner or a per-job container for self-hosted fleet runners so a model's Bash cannot leave anything behind; credit a `Read` of a saved `git diff` result (tool-results file) as diff coverage. The action puts its token in `.git/config` (the origin URL) before the model starts; a trusted `SessionStart` hook removes it for the session and the action restores it afterwards. The action's `allowed_non_write_users` mode would keep it out of `.git/config` with a credential helper but bypasses the actor check and switches on other hardening: evaluate it, or ask for an input that keeps the token out of the model's session entirely.
- [ ] Roll `edited` out to the fleet after this merges: add it to the `pull_request` types in each repo's `.github/workflows/review.yml` (`review-pin-bump` moves only the SHA pins, so re-render the caller from `examples/claude-review-caller.yml` with `repo-bootstrap --review` or edit the line by hand in the same PR as the pin bump). Until a repo has it, retargeting a PR after `REVIEWED` keeps the label; the verdict script still refuses to label a PR whose base changed during a run.
- [ ] `claude-review` phase 2: run the `review-eval` baseline (the harness is on main) against this policy before changing the check further.
- [ ] `claude-review` phase 3: per-finding verifier on a different model, fingerprint dedupe, shadow mode first.
- [ ] Re-export the workflow diagrams with the diagram-design plugin; feat-29 only edited the review label text (`REVIEWED by policy`) in the four `workflow*` files.
- [ ] After merge, `review-pin-bump` the fleet so callers get the new workflow; expect T2 PRs to need a human merge.
- [ ] `stop-typecheck`: compare findings as a multiset so a second identical new error in a file is counted (today set comparison lets it through).
- [ ] Rotate or cap `~/.claude/guard-log.jsonl` (see feat-24)
- [ ] Owner: drop the test-polluted entries (empty `cwd_repo`, from before fix-20) from `~/.claude/guard-log.jsonl` before tuning rules with `dnw-guard-stats`
- [ ] Log the `openspec-autonomy` allow path if allow-rate data turns out useful
- [ ] Add `dnw-doctor` warning when a hook is installed without `guard-log.sh` beside it
- [ ] Use `dnw-guard-stats` output to tune the noisiest ask rules
- [ ] `rules-gate`: support `prompt` (UserPromptSubmit) and `stop` events, then wire them in `claude/settings.example.json`.
- [ ] `rules-gate`: support the hookify plugin's `conditions` list (field, operator, pattern) for multi-condition rules.
- [ ] `rules-gate`: log each match through the shared guard-decision log helper once feat-24 lands.
