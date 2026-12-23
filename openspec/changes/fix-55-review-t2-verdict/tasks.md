## 1. Verdict
- [x] 1.1 Tests: policy-only holds exit 0 with `needs-human`; findings and errors still exit 1
- [x] 1.2 Exit 0 in `apply_labels` when every reason code is `t2`, `review_config` or `human_floor`

## 2. Second-check artifacts
- [x] 2.1 Tests: single and multi-artifact layouts merge identically; workflow shape
- [x] 2.2 Upload each batch under its own named directory, download with `merge-multiple: true`

## 3. Docs
- [x] 3.1 Update the verdict description
