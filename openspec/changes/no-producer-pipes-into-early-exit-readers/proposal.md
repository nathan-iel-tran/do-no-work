## Why
Issue #105. `scripts/review-eval/lib/reviewer.sh` pipes `printf '%s\n' "$yaml"` into awk programs, and `input-default.awk` exits as soon as it has its answer. The writer then takes SIGPIPE and, under `set -o pipefail`, the command substitution fails with `printf: write error: Broken pipe`. The workflow YAML now exceeds the pipe buffer, so `tests/review_eval_test.sh` fails on every run on ubuntu and macOS and `tests/claude_review_workflow_test.sh` fails on ubuntu, which blocks every PR. The same producer-into-early-exit-reader shape exists in other scripts and hooks, and in test fakes of `gh` that never read the stdin they are given (`--body-file -`).

## What Changes
- Guard hooks (`block-secrets`, `protect-lint-config`, `gate-self-merge`) and `post-pr-create` keep the pipe (a here-string needs a temp file, and a failed write reads as "no match") and drain it with a `grep_drain` helper; `grep` exit codes above 1 fail closed (deny in `block-secrets`, ask in `protect-lint-config` and `gate-self-merge`).
- Elsewhere, feed readers that may stop early (`awk ... exit`, `grep -q`, `head`) from a here-string or file, or make the reader consume all its input (`awk 'NR == 1'`), in `scripts/`, `bin/` and `claude/hooks/` wherever the script runs under `pipefail`.
- Fake `gh` in `tests/review_test.sh` drains stdin for `pr comment` and `pr edit`, as the real `gh` does.
- New test: `reviewer.sh` loads a workflow larger than a pipe buffer, padded after every key the readers match.
- No retries, no `|| true`, no SIGPIPE trapping.

## Non-goals
- No change to the output or exit codes of any script.
- `scripts/claude-review-lib/ledger.sh` `head -c 8000` over a blob is left open: it deliberately truncates a git blob.

## Impact
- Guard hooks: `gate-self-merge`, `block-secrets`, `post-pr-create`, `protect-lint-config`, `stop-gate` and `stop-typecheck` change how they read their input only; every decision is identical, so an agent can do nothing afterwards that it could not before. `post-pr-create` no longer misses a `claude-review` match when `gh api` is closed early by `grep -q`.
- Installed machines need only `dnw-apply`.
- Specs: `pr-tooling` (one requirement added).
- Code: the scripts above, `tests/review_eval_test.sh`, `tests/review_test.sh`, `changelog.d/fix-45.md`.
