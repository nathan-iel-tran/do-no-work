## 1. Tests first
- [x] 1.1 `tests/ci_workflow_test.sh`: same-repo user pull request routes to hosted macOS

## 2. Workflow
- [x] 2.1 `.github/workflows/ci.yml`: route only push and merge_group to the Mini

## 2b. Hosted-only breakage
- [x] 2b.1 `bin/pr-proof`: a non-ASCII argument made `printf %q` and the fence `awk` fail in a UTF-8 locale (hosted macOS, `en_US.UTF-8`; the Mini runs with the C locale); both now run under `LC_ALL=C`, with a test

## 3. Docs
- [x] 3.1 `docs/operations.md`, `docs/config.md`
- [x] 3.2 `changelog.d/chore-235.md`

## 4. Checks
- [x] 4.1 `bash tests/ci_workflow_test.sh`, `openspec validate chore-235-ci-hosted-macos --strict`
