## ADDED Requirements

### Requirement: Mini shards run eight suites at once

The `Tests` step SHALL run at most 8 suites at once in each shard on the self-hosted Mini, and the suites running at once across the parts SHALL NOT exceed 1.6 times the Mini's 10 cores.

#### Scenario: Self-hosted macOS shard
- **WHEN** the Tests step evaluates JOBS on a self-hosted macOS runner
- **THEN** it is 8
