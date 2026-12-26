## ADDED Requirements

### Requirement: Stop gate baseline
`stop-gate.sh --baseline` (PreToolUse) SHALL record, once per session and repo, a fingerprint of the work tree of the repo that holds `tool_input.file_path` (else the session cwd), and the Stop call SHALL skip its check while the tree still matches that fingerprint. The baseline call SHALL print nothing, SHALL never block, and SHALL read its input with a single `jq` process. The session id SHALL be reduced to `[A-Za-z0-9_-]` the same way in both calls, so they name the same baseline file.

#### Scenario: One parse per call
- **WHEN** `stop-gate.sh --baseline` receives a Bash input
- **THEN** `jq` is started once and nothing is printed

#### Scenario: Odd session ids
- **WHEN** the session id is `a b/c.d`, the baseline is taken on a tree the user left dirty, and Stop runs on the same tree
- **THEN** Stop skips the check
