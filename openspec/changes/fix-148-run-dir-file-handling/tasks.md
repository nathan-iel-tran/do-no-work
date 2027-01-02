## 1. Helpers
- [x] 1.1 `team_place_file`, `team_read_file`, `team_dir_plain` in `bin/team-lib.sh`; `team_fenced_file` places through `team_place_file`
## 2. Dispatcher
- [x] 2.1 Issue and answer files, the result and HANDOFF reads, the reap watcher, the worktree pointer and entry reads and the clone exclude file use the helpers
- [x] 2.2 The worktree pointer is checked before any git command in a worktree (resume, keep or remove, `safe-worktree-remove`, cleanup); the sandbox git paths come from the clone and the checked entry
- [x] 2.3 A worktree with no `.git`, a linked `.git` or a linked directory fails the pointer check before `safe-worktree-remove`; the reason tells the operator to delete the directory by hand
## 3. Tests and docs
- [x] 3.1 `tests/team_run_files_test.sh` with the lint-style check
- [x] 3.2 Pointer tests for resume, keep, remove and cleanup in `tests/team_eng_sandbox_test.sh`, `tests/team_dispatch_keep_test.sh`, `tests/team_dispatch_handoff_test.sh`
- [x] 3.3 `docs/scripts.md`, `changelog.d/fix-148.md`
