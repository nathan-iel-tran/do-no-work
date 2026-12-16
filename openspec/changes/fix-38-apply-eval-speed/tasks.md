## 1. Measure
- [x] 1.1 Time the four suites and list per-check and per-fork sinks (apply 70s, adversarial 48s, review_eval 23s, review_eval_run 25s locally)

## 2. apply_test and install.sh
- [x] 2.1 Build the origin once per suite, clone per case, copy with one tar pipe
- [x] 2.2 `install.sh` `place`: no `dirname` fork, `mkdir -p` only when the parent is missing

## 3. review-eval
- [x] 3.1 `run_with_timeout`: stop the watchdog when the command exits
- [x] 3.2 Canary check in one `jq` call; shell word and line counting in `mine.sh`
- [x] 3.3 Fewer forks in `fake-claude-adv`; one redundant `mine` run removed from `review_eval_test.sh`

## 4. Proof
- [x] 4.1 Check counts equal before and after (apply 60, adversarial 110, review_eval 54, review_eval_run 47)
- [x] 4.2 Each suite 5 runs and `JOBS=3 ./tests/run-all.sh` without a failure
- [x] 4.3 Changelog fragment, `openspec validate fix-38-apply-eval-speed --strict` and `--all --strict`
