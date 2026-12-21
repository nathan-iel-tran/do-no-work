## Why
The CI `Tests` step is throughput-bound: on macOS 54 suites sum to about 650s on 3 cores. After the parallel runner (feat-38) the biggest single suites are `apply_test` (70s locally before this change), `review_eval_adversarial` (48s), `review_eval` (23s) and `review_eval_run` (25s). Their time is not assertion work: each `apply_test` case rebuilds a 450-file repo with one `dirname`, `mkdir` and `cp` per file, every `dnw-apply` run pays about 230 avoidable forks in `install.sh`, and `run_with_timeout` in review-eval leaves its watchdog sleeping and waits up to one second after every reviewer run finishes.

## What Changes
- `tests/apply_test.sh` builds the origin repo once per suite and clones it for each case instead of copying and committing the checkout nine times; the copy uses one `tar` pipe.
- `install.sh` `place` no longer forks `dirname` and `mkdir -p` for every managed file when the parent directory exists.
- `scripts/review-eval/lib/common.sh` `run_with_timeout` kills its watchdog as soon as the command exits, so a finished run no longer waits for the next `sleep 1` tick. The timeout behaviour is unchanged.
- `scripts/review-eval/lib/adversarial.sh` checks canaries with one `jq` call instead of one per canary and file; `scripts/review-eval/lib/mine.sh` counts words and changed lines in the shell instead of spawning `wc`, `tr` and `awk` per PR.
- `tests/fixtures/review-eval/fake-claude-adv` and `tests/review_eval_test.sh` drop forks and one redundant `mine` run; every check is kept.

## Non-goals
- No assertion is removed or weakened; check counts per suite are unchanged.
- No change to `tests/run-all.sh`, `tests/team_*` or `tests/test_isolation_test.sh` (other PRs).
- No rewrite of `review-eval mine`; its cost is spread over about 700 small process spawns per run and is left open.
- No new flag or config knob.

## Impact
- Touches no guard hook and no deny rule; an agent can do nothing afterwards that it could not before.
- Behaviour of `install.sh`, `dnw-apply` and `review-eval` is unchanged, so no spec delta.
- No installed machine needs anything beyond `dnw-apply`.
