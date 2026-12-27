## ADDED Requirements

### Requirement: Mini shards run eight suites at once
`JOBS` on the self-hosted macOS shards of `.github/workflows/ci.yml` SHALL be 8. This replaces `JOBS=5` and the rule that the parts that run at once use the machine's cores once, in `chore-213-ubuntu-three-parts` and `fix-62-shard-tests`: the two parts that run at once oversubscribe the Mini's 10 cores on purpose, because most suites wait on child processes, and 8 measured fastest (329 s at 5, 273 s and 278 s at 8, 298 s at 12).

#### Scenario: The Mini value is read
- **WHEN** the `JOBS` expression of the Tests step is evaluated for `macos-latest` on a self-hosted runner
- **THEN** it is 8, and `tests/ci_workflow_test.sh` fails otherwise
