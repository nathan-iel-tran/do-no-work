## Why

fix-50: a macOS CI run on PR #88 printed `tar: Error exit delayed from previous errors.` next to an `apply_test.sh FAIL`. Three test suites copy the checkout with `tar -cf - ... | tar -xf -`; the extracting tar stops at the end-of-archive marker while the creator is still writing the record padding, so the creator gets a broken pipe and fails the copy. The same class (a producer piping into a reader that never drains) was listed for the fake `gh pr comment --body-file -` in `tests/review_test.sh`.

## What Changes

- `tests/apply_test.sh` `copy_repo`, `tests/drive_install_test.sh` and `tests/overlay_safety_test.sh` write the archive to a file and extract it from there: no pipe, so no broken pipe, same file set (tracked and untracked fixtures).
- The same race in production code is fixed the same way: `install.sh` `copy_tree`, `bin/team-security` `make_pass_dir` (which turned the broken pipe into `|| return 1`), `claude/hooks/stop-typecheck.sh` `ensure_base` and `scripts/review-eval/lib/adversarial.sh` `adv_populate_tools` (`git archive | tar -x`, now `git archive -o` then `tar -xf`).
- `tests/portability_test.sh` fails on any single-line `| tar` extract (with or without a dash on the mode) in `bin`, `scripts`, `tests`, `install.sh` or `claude/hooks`, with fixture cases; a pipe split over several lines is not detected.
- `tests/team_security_test.sh` puts a `tar` wrapper first on PATH that fails any archive created to stdout, so a pipe copy in `make_pass_dir` fails the suite.
- The `review_test.sh` fake already drains stdin for `pr comment` and `pr edit` since fix-45; the stale TODO item is removed. Every other fake `gh` that receives a `--body-file -` or `--input -` body (bootstrap, pin-bump, verdict, floor, second-check) already reads it.

## Non-goals

- No change to what any script copies, only how.

## Impact

- Touches no guard hook and no deny rule.
- Test harness only, so no spec delta (`skip_specs`).
