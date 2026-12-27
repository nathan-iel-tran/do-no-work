## Why

The macOS shard on the self-hosted Mini is the critical path of every CI run (Tests 281-315 s over 4 runs; the slowest Ubuntu part 99-161 s). At `JOBS=5` per part the two parts average about 6 of the Mini's 10 cores. Measured on the Mini with both parts at once and no CI job running: `JOBS=5` 329 s, `JOBS=8` 273 s and 278 s, `JOBS=12` 298 s. CPU seconds are the same at every value and no suite failed at 8.

## What Changes

- `.github/workflows/ci.yml`: `JOBS` on the self-hosted shards goes from 5 to 8.
- `tests/ci_workflow_test.sh` and `docs/config.md` follow.
- The pending changes `chore-213-ubuntu-three-parts` and `fix-62-shard-tests` say `JOBS=5` and "use the machine's cores once"; the requirement below replaces that wording when they are archived.

## Impact

- Spec: `pr-tooling`.
- The change edits `.github/workflows/ci.yml`, an owner-only path: owner-merge, after chore-219 (which splits the longest suites so the raise keeps its timeout margin).
