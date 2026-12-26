## Why
- A PR body edit restarts `claude-review` and its concurrency group cancels the older run on the same head. The cancelled matrix job keeps the bare name `claude-review / second-analyze` while the newer run reports `claude-review / second-analyze (b1, 13)`, and the cancelled `second-check` is skipped in the newer run, so no same-name success ever replaces them and `land.sh check` refuses on a red row. 14 of 31 recent PR heads had a second review run, and #185, #186 and #187 are refused on it.

## What changes
- `land.sh check` does not count a `CANCELLED` check when another check of the same non-empty workflow has a higher run id (parsed from the details URL) on the head. The newer run's own rows are judged as before.
- A cancelled check with no newer run of its workflow, no workflow name or no parseable run id still counts as red.
