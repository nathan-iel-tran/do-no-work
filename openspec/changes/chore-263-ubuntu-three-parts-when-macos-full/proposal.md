## Why

When the macOS rows are the full two parts (merge group, push, a pull request that changes CI files or whose touched suites are `full`), the Mini runs both macOS parts alongside the hosted Ubuntu legs. The fourth Ubuntu part then adds a hosted job without shortening the run, because macOS sets the wall time.

- Three Ubuntu parts when macOS runs full cost one fewer hosted job per full run.
- Prose-only and scoped pull requests keep four Ubuntu parts, since Ubuntu sets their wall time.

## What Changes

- `scripts/ci-plan.sh`: `emit()` holds Ubuntu parts 1 to 3 of 3 when the macOS rows are the full two parts, else parts 1 to 4 of 4.
- `.github/workflows/ci.yml`: the `static` job also runs `--check-parts 3`.
- `tests/ci_plan_test.sh`, `tests/ci_workflow_test.sh`: pin both Ubuntu row sets and both `--check-parts` calls.
- `docs/config.md`, `docs/scripts.md`, `docs/operations.md`: describe the 3-or-4 rule.

## Impact

Required checks `test (ubuntu-latest)` and `test (macos-latest)` keep their names. No shard name is required, so a missing `shard (ubuntu-latest 4/4)` on a full run leaves nothing pending.
