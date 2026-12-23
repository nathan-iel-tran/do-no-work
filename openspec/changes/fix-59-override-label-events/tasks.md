## 1. Tests first

- [x] 1.1 `tests/label_noise_workflow_test.sh`: for `pr-size.yml` and `comment-check.yml`, the job `if:` is false for `labeled` and `unlabeled` with `REVIEWED`, `needs-human`, `ready` and no label, and true for the override label (any case) and for `opened`, `synchronize`, `reopened`
- [x] 1.2 Same file: the `pr-size` concurrency group differs between a non-override label event and a `synchronize` event on the same PR, and is equal for the override label and `synchronize`

## 2. Code

- [x] 2.1 `.github/workflows/pr-size.yml`: job `if:` and concurrency group
- [x] 2.2 `.github/workflows/comment-check.yml`: job `if:`

## 3. Docs

- [x] 3.1 `docs/config.md` `pr-size` section; `changelog.d/fix-59.md`

## 4. Real check name

- [x] 4.1 Test first: a failing real check followed by a skipped caller run still makes `gate-self-merge.sh` ask (failed on the single-job `pr-size.yml`)
- [x] 4.2 `pr-size` work moved into `pr-size-check.yml` (real check `pr-size / check`); `human_floor`, policy test, `CLAUDE.md`, `docs/config.md`, `docs/scripts.md` and `docs/team.md` updated
