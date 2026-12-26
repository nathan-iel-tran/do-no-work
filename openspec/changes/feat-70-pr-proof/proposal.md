## Why

feat-70: a PR body Proof that does not match its output is the most repeated correction in the fleet. 109 `important proof` claude-review findings on 36 do-no-work PRs in 30 days, 77 of them in the last 7, and one run (#147) went `needs-human` on a stale Proof. Counts differ from the pasted output, the output was produced on an earlier head, or the new tests have no output. The rule is prose in the PR template and the implementer and eng cards, so it is typed by hand each time and caught by a reviewer each time.

## What Changes

- `bin/pr-proof`: runs a test command (`pr-proof [-C DIR] -- CMD...`) or reads a saved output file (`pr-proof --file FILE`), extracts the real counts from the output, and prints the fleet Proof block: one summary line `N ok, M FAIL, exit E, head SHA`, then the full output folded in `<details><summary>Full output</summary>` with the command first and a footer line repeating the counts and head. Counts come from the output, never typed by the caller: a `tests/run-all.sh` table (suites), a pytest or jest summary, or `ok` / `FAIL` result lines (this repo's suites, `go test`). No counts found is an error, not a block.
- `claude/agents/implementer.md` and `claude/agents/eng.md` tell the agent to build the Proof section with `pr-proof`.
- `eng.md` says "where `pr-proof` is allowed": the engineer allowlist lives in `bin/team-dispatch`, which this change leaves alone, so adding `Bash(pr-proof:*)` there is a follow-up.

## Non-goals

- The fleet `pr-template` check that fails when the summary counts are not in the pasted output: separate PR in `nathan-iel-tran/.github`.
- Checking that the stamped head is an ancestor of the PR head: needs the check to clone, follow-up.

## Impact

- Touches no guard hook and no deny rule.
- Specs: `pr-tooling` (new requirement for the script).
- Code: `bin/pr-proof`, `tests/pr_proof_test.sh`, `claude/agents/implementer.md`, `claude/agents/eng.md`, `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-70.md`.
- Installed machines need `dnw-apply` to get `pr-proof` into `~/.local/bin`.
