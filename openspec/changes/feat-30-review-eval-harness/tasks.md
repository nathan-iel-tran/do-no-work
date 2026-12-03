## 1. Tests first
- [x] 1.1 `tests/review_eval_test.sh`: revert mapping (body, commit message, title), fix to blame mapping, line remap across a base drift, location filters, window and attribution share, precision selection, determinism, rate-limit wait and abort
- [x] 1.2 Adapter cases: the current and the review-policy workflow shapes, the repo's real workflow, unsupported expression
- [x] 1.3 Runner with a shimmed `claude`: isolation, caps, statuses, resume, rate-limit stop
- [x] 1.4 Scorer with a stubbed judge, report buckets and variance, sheet
## 2. Code
- [x] 2.1 `scripts/review-eval/review-eval` and `lib/`
- [x] 2.2 Synthetic fixtures under `tests/fixtures/review-eval/`
## 3. Docs
- [x] 3.1 `docs/REFERENCE.md`, `docs/scripts.md`, `docs/operations.md`
- [x] 3.2 `changelog.d/feat-30.md`
## 4. Baseline
- [x] 4.1 Mine the fleet, report counts, run the current reviewer on at most 10 recall cases once, paste output in the PR
