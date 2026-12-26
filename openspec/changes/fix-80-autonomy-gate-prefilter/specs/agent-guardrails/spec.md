## ADDED Requirements

### Requirement: Autonomy gate pre-filter
`autonomy-gate.sh` SHALL decide a Bash call in bash, without starting `python3`, when the payload is under 20,000 characters, the `command` value has no `\u`, `\/` or `$'` escape, and the command text with line continuations, quotes and backslashes removed matches none of `push`, `merge`, `api`, `graphql`, `update-ref`, `commit`, `verify`, `hookspath`, `SKIP=`, `HUSKY=`, `GIT_CONFIG`, `alias`, `.claude`, `claude/hooks` or `autonomy-level`, case-insensitively. Any other call SHALL go to `autonomy_gate.py`. Every tamper target the scan matches (`.claude/autonomy-level`, `.claude/hooks`, `do-no-work/claude/hooks`, `autonomy-level`, or a relative path after a `cd` into one of them) contains `.claude`, `claude/hooks` or `autonomy-level`, so a write to one SHALL always reach the scan.

#### Scenario: Paths that only contain the word claude
- **WHEN** the command is `cat /tmp/claude-1000/scratch/notes.txt` or `ls ~/Github/claude-tools`
- **THEN** `python3` is not started and no decision is made

#### Scenario: Guarded paths still reach the scan
- **WHEN** the command names `~/.claude/projects`, `~/Github/do-no-work/claude/hooks/x.sh`, `x/autonomy-level`, `~/.CLAUDE` or `~/.cla""ude/x`
- **THEN** `python3` is started

#### Scenario: Split and relative tamper writes
- **WHEN** the command is `cat /tmp/claude-1000/a > ~/.cla""ude/hooks/a.sh` or `cd ~/.cla'u'de/hooks && rm x.sh`
- **THEN** the hook answers `ask`
