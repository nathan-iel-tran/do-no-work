## Why

feat-62, from the factory speed report of 24 Dec 2026 (30 merged PRs, #107 to #143, quick wins Q1, Q3, Q4 minus the `ci-wait` tool, which is a separate PR). A PR's active time is pushes times check wall time; most extra pushes had causes a script or a rule removes:

- 6 close-and-reopen cycles to refresh the review, each rerunning the whole CI on an unchanged head. The advice that existed ("close and reopen after a body edit") only holds where the repo's review workflow does not list `edited`. do-no-work lists it, so the edit alone reruns the review. A plain rerun replays the old event payload and reads the old body.
- 4 of 18 red heads were static suites that take seconds locally (`portability_test`, `review_pin_bump_test`, `help_flags_test`).
- 17 rounds were pushes made while the previous head's checks were still running; #134 pushed 5 times in 16 minutes.
- #137 merged main into a red head twice without fixing it.

## What Changes

- `post-pr-create` adds one refresh rule to the CI-review and unknown-path messages: body changed and the repo's review workflow lists `edited`, the edit alone refreshes the review; body changed and `edited` is not listed, close and reopen; body unchanged and red only on coverage, `gh run rerun <review-run>` without `--failed` (the model job `analyze` is green and the scoring job `review` is red, so `--failed` would score the same findings again).
- `scripts/prepush-fast.sh` runs the fast static suites (`portability`, `docs_links`, `help_flags`, `review_pin_bump`, `ci_workflow`), `scripts/changelog.sh check` and the CI shell-syntax loop in parallel, prints the log of each failure and exits 1 if any fails. `.pre-commit-config.yaml` runs it as a `pre-push` hook beside `pr-size`. It needs no network and no `gh`.
- The autobuild skill gets three rules: how to refresh a review (above), batch a round's fixes and its Proof update into one push and do not push while your own checks run unless the head is already known red, and a red head gets a fix, never a bare merge of main.
- `scripts/prepush-fast.sh` checks the working checkout (staged and untracked files included), not the pushed ref. Checking the ref would need a temporary checkout of it; that is left out and the limit is documented.
- `tests/prepush_fast_test.sh` covers the script (pass, a failing suite is named with its output, a syntax error in each of `install.sh`, `tests/`, `bin/` and `claude/hooks/`, a missing suite fails, the three git environment variables are cleared, the temp dir is removed after a normal run and after SIGINT and SIGTERM) and the hook wiring; `tests/hooks_test.sh` covers the new hook message; `tests/autobuild_rules_test.sh` covers the skill text. `tests/review_pin_bump_test.sh` gets a cleanup trap, since the hook now runs it on every push.

## Non-goals

- `ci-wait` log output (PR B, Q4 tool), the merge queue concurrency (Q2), BLOCK comments (Q5) and all larger items.
- No change to a guard hook, the deny rules or any settings file. `post-pr-create` is not a guard hook; it only adds context text and never labels.
- The autobuild skill rules are specified in the `autobuild-skill` delta of this change (the capability is new, as in docs-8, docs-9 and autobuild-outcome-depth).
- No bash 3.2 container and no slow suite in the hook (see design).

## Impact

- Guard hooks and deny rules: not touched. An agent can do nothing afterwards that it could not before; the hook can only block its own push.
- An already-installed machine needs `dnw-apply` for the hook text and skill. The pre-push hook arrives with the repo's `.pre-commit-config.yaml`; `precommit-install` already installs `pre-push` (it is in `default_install_hook_types`), and an existing clone needs `pre-commit install --hook-type pre-push` only if that hook type was never installed, which feat-56 already did.
- Affected specs: `pr-tooling` (new requirement), `session-hooks` (modified requirement, based on the pending docs-12 text), `autobuild-skill` (new requirements).
- Affected code: `claude/hooks/post-pr-create.sh`, `claude/skills/autobuild/SKILL.md`, `scripts/prepush-fast.sh`, `.pre-commit-config.yaml`, `tests/`, `docs/hooks.md`, `docs/skills.md`, `docs/config.md`, `docs/scripts.md`.
