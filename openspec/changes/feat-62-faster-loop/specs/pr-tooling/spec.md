## ADDED Requirements

### Requirement: Fast static checks before push
`.pre-commit-config.yaml` SHALL run `scripts/prepush-fast.sh` at the `pre-push` stage with `always_run` and `pass_filenames: false`. The script SHALL run in parallel the suites `portability_test.sh`, `docs_links_test.sh`, `help_flags_test.sh`, `review_pin_bump_test.sh` and `ci_workflow_test.sh`, `scripts/changelog.sh check`, and `bash -n` over every `install.sh`, `tests/*.sh`, `bin/*` and `claude/hooks/*.sh` whose first line names bash. It SHALL print `ok <name>` or `FAIL <name>` per step, print the captured output of each failed step, and exit 1 when any step failed. A listed suite that does not exist SHALL be a failure. It SHALL clear `GIT_DIR`, `GIT_WORK_TREE` and `GIT_INDEX_FILE`, SHALL NOT call `gh` or the network, and SHALL remove its temporary directory on exit, SIGINT and SIGTERM. It does not stop a step that is already running when it is interrupted; each step ends by itself within seconds. It checks the working checkout (staged and untracked files included), not the ref being pushed.

#### Scenario: All steps pass
- **WHEN** every suite, the changelog check and the syntax check pass
- **THEN** it prints `ok` for each step and exits 0

#### Scenario: One suite fails
- **WHEN** one suite exits non-zero
- **THEN** it prints `FAIL <suite>` followed by that suite's output, the other steps still report, and it exits 1

#### Scenario: Syntax error in a script
- **WHEN** a bash script has a syntax error
- **THEN** the syntax step fails and names the file

#### Scenario: Missing suite
- **WHEN** a listed suite file is absent
- **THEN** it fails that step and exits 1

#### Scenario: Interrupted
- **WHEN** it receives SIGINT or SIGTERM mid-run
- **THEN** it exits non-zero and leaves no temporary directory

#### Scenario: Run from a git hook
- **WHEN** `GIT_DIR` is set in the environment
- **THEN** the suites run without it
