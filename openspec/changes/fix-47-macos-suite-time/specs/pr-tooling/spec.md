## ADDED Requirements

### Requirement: Isolated suites run once
The test_isolation shards (`tests/test_isolation_test.sh`, `tests/test_isolation_2_test.sh`, `tests/test_isolation_3_test.sh`) SHALL together run the hook suites they cover (the `tests/*_test.sh` files that name `/claude/hooks`, listed by `tests/isolation-suites.sh`) under an empty `HOME` with `CLAUDE_GUARD_LOG` unset, each suite in exactly one shard, and check that each passes and leaves no guard log. A shard SHALL give each suite the caller's npm cache (`npm_config_cache`, else `~/.npm`), so a check that needs a cached package runs under the empty `HOME` as it does directly, and SHALL print a `note` line for every `skip` line a covered suite prints. When `tests/run-all.sh` selects every shard, it SHALL NOT run those covered suites a second time: it SHALL report each as `covered` in the result table and run it only inside a shard. When the selection leaves a shard out (for example `--only 'hooks*'`), the covered suites SHALL run directly.

#### Scenario: Covered suite is not run twice
- **WHEN** `tests/run-all.sh` runs with every isolation shard selected and a covered suite `hooks_test.sh`
- **THEN** the table lists `hooks_test.sh` as `covered` and its checks appear once, in a shard's output

#### Scenario: Filtered run still runs the suite
- **WHEN** the user runs `tests/run-all.sh --only 'hooks*'`
- **THEN** `hooks_test.sh` runs directly and the table lists it as `pass` or `FAIL`

#### Scenario: Every covered suite has one shard
- **WHEN** the suites listed for each shard by `tests/isolation-suites.sh --shard <k>` and `--timed` are put together
- **THEN** they equal the full covered list with no suite listed twice

#### Scenario: A cached package is still found under the empty HOME
- **WHEN** a shard runs a covered suite that reads the npm cache from `npm_config_cache` or `$HOME/.npm`
- **THEN** the suite sees the caller's cache path, not a path under the empty `HOME`
