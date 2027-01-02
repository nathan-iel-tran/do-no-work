## ADDED Requirements

### Requirement: Implementer live check
After its last commit and before its review, the implementer SHALL run `dnw-verify --check` from the worktree (`env -C <worktree>`), in the foreground under the 270 s limit. When the repo has a verify skill and the diff changes what the running app does, it SHALL run `dnw-verify --feature "<one-line summary>"` and put the receipt summary under `## Proof`. A run that does not exit 0 SHALL be fixed at its cause, never skipped, and the skill SHALL NOT be weakened; a failure the implementer cannot fix (no Docker or Chrome, missing local keys, the foreground timeout firing with no receipt) or one that reproduces once on a worktree of the base in code the diff does not touch SHALL be reported under `## Proof` and `Open` with the log paths, never as a pass and never looped. The receipt or the one-line note SHALL go after the `pr-proof` block's closing `</details>` so `pr-push` keeps it. A repo with no skill, or a diff that cannot change the app (docs, tests, CI), SHALL get one line under `## Proof` and SHALL NOT block. A receipt names the commit it ran on, so a later fix that changes what the app does SHALL be verified again, and any other later fix keeps the receipt with Proof showing its commit.

#### Scenario: App-changing diff in a repo with a skill
- **WHEN** the diff changes what the running app does and the repo has a verify skill
- **THEN** the implementer runs `dnw-verify --feature` and the receipt summary is under Proof

#### Scenario: No skill or no app change
- **WHEN** `dnw-verify --check` finds no skill, or the diff is docs, tests or CI only
- **THEN** Proof says so in one line and the work goes on

#### Scenario: Card drops the step
- **WHEN** the live-check step is removed from the card
- **THEN** `tests/implementer_agent_test.sh` fails
