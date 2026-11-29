## ADDED Requirements

### Requirement: Guard decision log
Every guard hook that answers `deny` or `ask` SHALL append one JSON line to `${CLAUDE_GUARD_LOG:-$HOME/.claude/guard-log.jsonl}` with the fields `ts` (UTC ISO 8601), `hook`, `rule` (a short id), `decision` (`deny` or `ask`), `cmd_sha` (the first 12 hex characters of the SHA-256 of the command) and `cwd_repo` (the basename of the working directory). It SHALL NOT write the raw command. It SHALL write nothing for `allow` or for no decision. When the write fails it SHALL report on stderr once and SHALL NOT change the hook's decision or exit code. `dnw-guard-stats` SHALL print the count of entries per hook, rule and decision for the last N days (default 7), highest count first.

#### Scenario: Deny is logged
- **WHEN** `autonomy-gate` denies `git push origin main`
- **THEN** one line is appended with `hook` `autonomy-gate`, `decision` `deny`, a 12-hex `cmd_sha`, and no part of the command text

#### Scenario: Allow is not logged
- **WHEN** a hook allows a command or makes no decision
- **THEN** the log is unchanged

#### Scenario: Log write fails
- **WHEN** the log path is unwritable
- **THEN** the hook prints the same decision and exit code as without logging, and stderr carries one `guard-log:` warning

#### Scenario: Stats
- **WHEN** the log holds entries older and newer than N days
- **THEN** `dnw-guard-stats -d N` counts only the newer entries, one row per hook, rule and decision, highest first

#### Scenario: Logging never changes the decision
- **WHEN** the helper is missing, throws, or the command holds a lone surrogate
- **THEN** the hook still prints exactly one decision JSON line, with one `guard-log:` warning on stderr

#### Scenario: No relative log path
- **WHEN** `HOME` is empty and `CLAUDE_GUARD_LOG` is unset, or `CLAUDE_GUARD_LOG` is relative
- **THEN** nothing is written and one `guard-log:` warning is printed
