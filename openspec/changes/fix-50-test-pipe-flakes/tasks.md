## 1. Tests first

- [x] 1.1 `tests/portability_test.sh`: scan for `| tar -x` copy pipelines with fixtures (fails on every current pipe); `tests/team_security_test.sh` tar wrapper

- [x] 1.2 `tests/install_test.sh`: fake `tar` failing on extract and on create under `install.sh --no-deps --copy`; non-zero exit, no `dnw-copy.*` left in TMPDIR

## 2. Code

- [x] 2.1 `tests/apply_test.sh` `copy_repo`: archive to a file, then extract
- [x] 2.2 `tests/drive_install_test.sh`, `tests/overlay_safety_test.sh`: same
- [x] 2.3 `install.sh`, `bin/team-security`, `claude/hooks/stop-typecheck.sh`, `scripts/review-eval/lib/adversarial.sh`: archive to a file, then extract
- [x] 2.4 Audit fake `gh` stubs for unread stdin (`--body-file -`, `--input -`): none left

## 3. Docs

- [x] 3.1 changelog.d/fix-50.md, TODO.md (both items removed)
- [x] 3.2 `openspec validate fix-50-test-pipe-flakes --strict`
