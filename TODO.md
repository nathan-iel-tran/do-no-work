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
- [ ] Team: put a timeout on `gh` calls made while the dispatch/librarian lock is held (`team_scope_init`, `gh_run`); a hung `gh search repos` stalls the tick and blocks the next one (PR #72 review).
- [ ] feat-36 follow-up: draw the software team flow (label, dispatch, run, PR, review, lessons) with the diagram-design plugin and index it in `docs/diagrams.md`.
- [ ] feat-36 follow-up: multi-host claims. Two hosts on one GitHub account can both read a `ready` issue before either claims it; add a claim handshake (compare-and-set on the `claimed:eng` label or a claim comment) before running more than one dispatcher.
- [ ] feat-36 follow-up: spec the `claude/agents/` and `bin/team-*` surfaces in `openspec/specs/` when the change is archived, and update the "not yet specified" list in `CLAUDE.md`.
- [ ] feat-37 follow-up: archive `feat-36-software-team` before `feat-37-team-question`; the feat-37 delta modifies requirements feat-36 adds, so archiving feat-37 first fails.
- [ ] feat-39 follow-up: archive `feat-37-team-question` before `feat-39-team-topic-scope`; the feat-39 Zero-token status text carries feat-37's question wording, so the other order drops it.
- [ ] feat-41 follow-up: after feat-40 lands, add the `claude-review` policy rule that blocks a behaviour-changing engineer PR with no verify receipt in its `## Proof` (and looks twice at a PR that edits a verify skill and carries its receipt). Not in feat-41: it touches `scripts/claude-review-*` and the workflows.
- [ ] feat-41 follow-up: a verify skill in every deployable repo; the `verify coverage` section of `team-status --coverage` and the chief hook lists the gaps.
- [ ] feat-48 follow-up: on a host, run one engineer on a repo with a `.claude/team.json` and a denied command, and confirm that the user-level hooks load next to `--settings` and that `permission_denials` has the documented shape (written from the docs: `claude` could not be started in the sandbox the change was built in).
- [ ] feat-48 follow-up: bump the comment-check pin in `bin/team-dispatch` together with the one in `.github/workflows/comment-check.yml` (`review-pin-bump` moves only the workflow).
- [ ] feat-48 follow-up: archive `feat-41-verify-receipts` before `feat-48-eng-permissions`; both add requirements to `software-team`.

