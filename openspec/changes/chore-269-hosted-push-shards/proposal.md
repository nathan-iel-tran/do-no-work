## Why

The two self-hosted Mac Mini runners carry the full macOS set of every push to `main`. Counter readings since boot (29 Dec 2026, 57 h, 47 merged pull requests) put a full macOS set at about 1,727 core-seconds, and after #336 most merges end with one on push. Nothing gates on the push run: the merge gate, `land.sh` and the lander read pull request and merge group statuses, and `/deploy` watches `release.yml`.

- Moving the push run to GitHub-hosted `macos-latest` takes about 1,010 core-seconds per merged pull request off the Mini (modelled).
- Hosted macOS is free for a public repository and the `shard` job already runs there for fork and bot pull requests, so every step conditional on `runner.environment` already has a hosted branch.

## What Changes

- `.github/workflows/ci.yml`: `push` leaves the Mini condition of the `shard` job's `runs-on`. Pull request (same-repo, by a user) and `merge_group` stay on the Mini. Job names, the `dedupe` call, the `test (<os>)` jobs and every `if:` stay as they are.
- `tests/ci_workflow_test.sh`: a push routes macOS to `macos-latest`; the shard timeout stays 30 minutes.
- `tests/team_chief_flags_test.sh`: cases with no locale of their own run under `LC_ALL=C` instead of the caller's. A full run on hosted `macos-latest` (the runner has `LC_ALL=en_US.UTF-8`) failed one case of this suite: the guard denied `ready` plus a zero-width space for a different reason under a UTF-8 locale, so the pinned message did not match. The guard's decision (deny) was the same; the UTF-8 cases keep their explicit locale.
- `docs/config.md`, `docs/operations.md`: routing and the undo.

## Impact

Required checks keep their names. A hosted Mac that GitHub fails to supply turns the push run on `main` red with no test failure; it gates nothing. A macOS-only break is still found by the full push run, now on the hosted image instead of the Mini's, so a difference between the two images can show a red or hide a failure only the Mini would see.
