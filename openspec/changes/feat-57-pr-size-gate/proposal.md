## Why

feat-57: do-no-work PRs take hours because big PRs go through several review rounds, and every round is a full CI run (macOS included). The owner's rule is PRs of about 500 changed lines, reviewed before CI. Nothing enforces it today, so it relies on whoever (or whichever engineer run) opens the PR remembering it.

## What Changes

- `bin/pr-size`: counts a PR's changed lines (added plus deleted) and fails over a limit. `pr-size event <payload>` is the CI mode: PR number and repo come from the GitHub event payload, file counts and labels from the GitHub API at run time, never from a checkout. `pr-size local [BASE]` is the same count over `git diff BASE...HEAD`, for a branch with no PR yet.
- Excluded from the count: `changelog.d/*`, `openspec/changes/*` and the globs listed in `.github/pr-size.conf` (generated files, fixtures). The same file sets `limit` (500) and `label` (`large-pr`; never a label automation sets). It is read at the PR's base commit, and the config, the workflow and `bin/pr-size` join `human_floor` in `.github/review-policy.json`.
- The `large-pr` label overrides the limit; the check prints the count either way and says how to override.
- `.github/workflows/pr-size.yml`: job `pr-size` on `ubuntu-latest`, re-run on `labeled` and `unlabeled` so the label takes effect without a manual re-run.
- Engineers: `Bash(pr-size:*)` joins the default `--allowedTools` list and the checks section `team-dispatch` appends to every role's prompt has the engineer run `pr-size local` before it opens the PR; over the limit it writes a `question` proposing the split instead of opening the PR.
- `CLAUDE.md` gets an `## Enforced rules` table with this rule, and the rule is not restated as prose anywhere else.

## Non-goals

- Reviewer pass before push and a dispatcher-side size gate on engineer PRs: specced as group 3 in `tasks.md`, not built here (needs a restructure of when the engineer pushes, and a decision on which repo's config the dispatcher reads).
- Rolling the check out to the other fleet repos (an org-level reusable workflow): follow-up, listed in `tasks.md`.
- Making `pr-size` a required status check: a branch-protection change the owner makes after this merges.

## Impact

- Touches no guard hook and no deny rule. The default engineer allowlist gains one rule that runs a read-only script.
- Specs: `pr-tooling` (new requirements for the check and the script), `software-team` (engineer allowlist and contract).
- Code: `bin/pr-size`, `.github/workflows/pr-size.yml`, `.github/pr-size.conf`, `.github/review-policy.json`, `tests/claude_review_policy_test.sh`, `bin/team-dispatch` (one allowlist rule, one prompt line), `tests/pr_size_test.sh`, `tests/team_checks_run_test.sh`, `tests/team_dispatch_handoff_test.sh`, `docs/scripts.md`, `docs/REFERENCE.md`, `docs/config.md`, `examples/team/config.json`, `CLAUDE.md`, `changelog.d/feat-57.md`, `TODO.md`.
- Installed machines need `dnw-apply` to get `pr-size` into `~/.local/bin`.
