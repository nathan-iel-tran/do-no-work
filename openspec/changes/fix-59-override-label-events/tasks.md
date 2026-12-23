## 1. Tests first

- [x] 1.1 `tests/label_noise_workflow_test.sh`: for `pr-size.yml` and `comment-check.yml`, the job `if:` is false for `labeled` and `unlabeled` with `REVIEWED`, `needs-human`, `ready` and no label, and true for the override label (any case) and for `opened`, `synchronize`, `reopened`
- [x] 1.2 Same file: the `pr-size` concurrency group differs between a non-override label event and a `synchronize` event on the same PR, and is equal for the override label and `synchronize`

## 2. Code

- [x] 2.1 `.github/workflows/pr-size.yml`: job `if:` and concurrency group
- [x] 2.2 `.github/workflows/comment-check.yml`: job `if:`

## 3. Docs

- [x] 3.1 `docs/config.md` `pr-size` section; `changelog.d/fix-59.md`

## 4. Follow-ups (owner decision)

- [ ] 4.1 Move the `pr-size` work into a called workflow so a skipped label event cannot replace an earlier failing `pr-size` result (renames the check to `pr-size / check`)
