# autobuild-skill Specification

## Purpose
TBD - created by archiving change docs-9-autobuild-loop. Update Purpose after archive.
## Requirements
### Requirement: Review before push and single report
The skill SHALL direct each builder agent to plan then implement test-first, run the targeted suites, `pr-size local` and an independent reviewer on the local diff in parallel before pushing, push only after that review passes, wait for CI in the background until every required check is green, and report once at the end.

#### Scenario: Builder finishes a round
- **WHEN** a builder has a local commit
- **THEN** it pushes only after the local-diff review passes and reports only after CI is green

### Requirement: Main session gate order
The skill SHALL have the main session run the final-head independent review, then (in do-no-work, once feat-59 lands) `review-pass <owner/repo> <pr> <full-head-sha> <verdict-file>` with the reviewer agent's verbatim verdict, then confirm CI green. `REVIEWED` comes from CI, or under a written grant the main session may apply it; labelling and merging are separate calls, followed by `dnw-apply` where granted. It SHALL never run two PRs on the same files at once, and in do-no-work a docs-only PR still gets a final-head reviewer.

#### Scenario: Two PRs touch one file
- **WHEN** two features touch the same file
- **THEN** they are not in flight at the same time

### Requirement: Scout and plan checks
The skill SHALL have scout refuse to pick overlapping features for parallel builds, and have each builder's plan checked by an independent subagent before code, with boundary work (`bin/team-*`, hooks, agent cards, install) also getting an independent design or spec review first.

#### Scenario: Boundary change
- **WHEN** a feature edits a hook
- **THEN** its design is independently reviewed before any code

### Requirement: ci-wait documents the foreground cap
`bin/ci-wait` SHALL state in its header that a foreground Bash call is capped at 10 minutes and name the `run_in_background` and `CI_WAIT_TIMEOUT=570` patterns.

#### Scenario: Reading the header
- **WHEN** a caller reads the ci-wait header
- **THEN** it names the 10-minute cap and both patterns

