## Why
Measured on 20 to 27 Dec 2026 transcripts: in 121 implementer runs that pushed, 2,878 of 6,817 API calls (42%) and $218 of $403 (54%, list-price proxy) came after the first push. The median run took 28 calls to reach the push and 15 after it. 7.6% of all implementer calls consume a `ci-wait`, `sleep` or `gh pr checks` result ($85, plus $63 of cache-rewrite premium on the call after a wait).

A builder waiting on CI rereads its whole 100K+ context on every wait call. A shell loop costs nothing, and a fixer started fresh on a red check begins at about 35K.

## What Changes
- **`implementer` card**: after the push and the PR the builder hands back at once with `CI: pending` on that head. It never runs `ci-wait`, `gh pr checks --watch`, `sleep` or any other wait. The review-before-first-push rules, the review cap and the `changelog.d/` exemption are unchanged. The description line and the "card wins" sentence name waiting for CI instead of the CI wait.
- **Fix run**: a brief that names an existing PR, its worktree, its head and the red check names is a fix run. The builder reads `gh run view <run> -R <owner/repo> --log-failed`, fixes the cause, runs that suite locally, commits, has the delta reviewed, refreshes the PR body Proof when it changed, pushes once and hands back `CI: pending` again.
- **`bin/pr-wait-settled <owner/repo> <pr>...`**: a watcher with no model in it. It polls until every check on every named PR has settled, or the timeout, and prints one line per PR: number, full head SHA, `green`, `red:` with check names and run IDs, `pending:` with a count on timeout, or `none reported`. Exit 0 all green, 1 any red, pending or none reported, 2 on usage or gh failure. It strips `AI_AGENT` and `CLAUDECODE` from gh's environment so gh's 870-character wait hint never reaches the caller, and still shows gh's real error.
- **`investigator` card** (Collect): after builders hand back `CI: pending` it runs the watcher once for the batch in the foreground at a 270 s timeout under a Bash `timeout` of 300000, calling it again on `pending`. A red PR gets a fresh foreground `implementer` on the same worktree, at most 3 fix runs per PR, then it is reported red as it stands.
- **`autobuild` skill**: the main session runs `pr-wait-settled` with `run_in_background` for the batch and sends a fresh `implementer` for a red PR; rule 7 and the closing wait lines follow.
- Docs: `docs/scripts.md`, `docs/REFERENCE.md`, `docs/skills.md` card text. Tests: `tests/pr_wait_settled_test.sh` (new) and the card suites.

## Impact
- Code: `claude/agents/implementer.md`, `claude/agents/investigator.md`, `claude/skills/autobuild/SKILL.md`, `bin/pr-wait-settled` (new), docs and tests as above, `changelog.d/feat-180.md`.
- No installer change: both installers place every `bin/` script and every `claude/agents/*.md` without listing them.
- `bin/ci-wait` is unchanged and stays for the parent and for humans.
- Re-measure after install with the speed script over transcripts from the install date: target implementer wait share 0 and post-push calls under 10% of calls.
