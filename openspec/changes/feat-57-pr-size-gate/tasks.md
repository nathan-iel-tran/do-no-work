## 1. Tests first

- [x] 1.1 `tests/pr_size_test.sh`: event mode against a fake `gh` and payloads: within the limit, over it, exactly at it, excluded paths, override label read from the API, two-page file list, short file list, API failure, bad config key, a PR that edits its own config (`exclude *`, `limit 99999`, `label REVIEWED`), reserved override labels, non-ASCII paths
- [x] 1.2 `tests/pr_size_test.sh`: local mode in a throwaway repo: over the limit, renamed file counts 0, binary file counts 0, no base ref, config read at the base ref, non-ASCII paths and renames
- [x] 1.3 `tests/team_dispatch_handoff_test.sh`: the default list grants `Bash(pr-size:*)`; `tests/team_checks_run_test.sh`: the run prompt tells the engineer to run `pr-size local` before the PR, with and without declared checks
- [x] 1.4 `tests/claude_review_policy_test.sh`: `.github/pr-size.conf`, `.github/workflows/pr-size.yml` and `bin/pr-size` are `human_floor` under this repo's policy

## 2. Code

- [x] 2.1 `bin/pr-size` (`event`, `local`), `.github/pr-size.conf`
- [x] 2.2 `.github/workflows/pr-size.yml`, `.github/review-policy.json` `human_floor`
- [x] 2.3 `bin/team-dispatch` default allowlist and checks prompt
- [x] 2.4 `docs/scripts.md`, `docs/REFERENCE.md`, `docs/config.md`, `examples/team/config.json`, `CLAUDE.md` `## Enforced rules` row, `changelog.d/feat-57.md`, `TODO.md`

## 3. Follow-ups (not in this change)

- [ ] 3.1 Review before push: the engineer runs the `reviewer` agent over its own diff before `git push`, and the dispatcher refuses a PR whose branch was pushed without it. Needs the push moved behind a dispatcher-run step (today the engineer pushes in step 1 of the Finish section of `eng.md`) and a spec for what a review verdict blocks.
- [ ] 3.2 Dispatcher size gate: `finalize_pr` runs `pr-size` over the opened PR against the target repo's config and ends the run `blocked` with `PR over the limit` instead of leaving it to the repo's CI. Decide which config a repo with none gets.
- [ ] 3.3 Roll `pr-size.yml` out as an org reusable workflow next to `comment-check.yml`, then make `pr-size` a required check in branch protection.
- [ ] 3.4 Split in the run: let the engineer open the first piece as `Part of #n` and file the rest, once the dispatcher can keep an issue open past a merged PR.
