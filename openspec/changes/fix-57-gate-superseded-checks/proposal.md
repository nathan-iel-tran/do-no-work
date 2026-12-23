## Why
- A PR body edit starts a new `claude-review` run and its concurrency group cancels the old one. The cancelled `second-analyze` job keeps a name the new run's matrix job (`second-analyze (b1, 16)`) does not reuse, so it stays the newest entry under that name and `gate-self-merge` asks "1 failing check(s)" on PR #138 at f397e628 although the latest run is green.

## What changes
- `gate-self-merge` ignores a `cancelled` check only when a newer run (higher run id) of the same workflow on the same head completed with every job `success` or `skipped`.
- A cancelled check with no such run, or with no workflow name or run id to compare, still asks. Failure, timed out, action required and pending always ask. A parse error asks.
