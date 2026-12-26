## ADDED Requirements

### Requirement: Stop gate baseline
`stop-gate.sh --baseline` (PreToolUse) SHALL record, once per session and repo, a fingerprint of the work tree of the repo that holds `tool_input.file_path` (else the session cwd), and the Stop call SHALL skip its check while the tree still matches that fingerprint. The baseline call SHALL print nothing, SHALL never block, and SHALL read an input that is one JSON object with string (or absent) session id, cwd and file path with a single `jq` process. Every field SHALL get the same value the Stop call derives from the same input, whatever characters it holds (newlines, tabs, NUL, leading or trailing spaces, unicode), so both calls name the same baseline file and repo.

#### Scenario: One parse per call
- **WHEN** `stop-gate.sh --baseline` receives a Bash input
- **THEN** `jq` is started once and nothing is printed

#### Scenario: Odd session ids
- **WHEN** the session id is `a b/c.d`, the baseline is taken on a tree the user left dirty, and Stop runs on the same tree
- **THEN** Stop skips the check

#### Scenario: Fields with newlines
- **WHEN** the session id or cwd holds a newline, or cwd ends in one, and the baseline is taken on a tree the user left dirty
- **THEN** Stop on that tree skips the check
