## Why
`autonomy-gate.sh` runs on every Bash call. Its bash pre-filter sends a command to python (about 80 ms) when the text contains the bare word `claude`, so every command that touches a path such as `/tmp/claude-<uid>/...` (the session scratchpad) or `~/Github/claude-tools` pays the python start-up even though the tamper scan can only fire on `.claude`, `claude/hooks` or `autonomy-level`. Over 19-25 Dec, 48.5% of 14,931 Bash calls took the python path; 20% of them only because of that bare word.

## What Changes
- The pre-filter keyword `claude` becomes `\.claude|claude/hooks`. Everything the python tamper scan can match (`TGT_RE`, a `cd` into `.claude`, `.claude/hooks` or `do-no-work/claude/hooks`, the legacy regexes) contains one of `.claude`, `claude/hooks` or `autonomy-level`, after the same quote, backslash and line-continuation removal the pre-filter already does.
- `docs/hooks.md` lists the new keywords.

## Impact
- Specs: `agent-guardrails` (the pre-filter is now a stated requirement).
- Code: `claude/hooks/autonomy-gate.sh`, `tests/hooks_test.sh`, `docs/hooks.md`, `changelog.d/fix-80.md`.
- Guard contract hook: owner merge. No decision changes: a replay of the 3,106 real commands from 19-25 Dec that move to the fast path gave the same decision before and after at both dial levels.
