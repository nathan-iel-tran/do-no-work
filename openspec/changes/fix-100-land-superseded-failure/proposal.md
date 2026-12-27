## Why
- On 26-27 Dec 2026 `land.sh check` refused do-no-work #198 with `red: claude-review / review (failure)` although a later run of that same check on the same head had passed, so the merge needed a manual workaround. The same refusal hit a second fleet repo's PR that week. fix-93 excused only `CANCELLED` rows; a `FAILURE` or `TIMED_OUT` row replaced by a newer passing run still counted.

## What changes
- `land.sh check` does not count a non-green completed row when a row with the same name and workflow name, from an Actions run with a strictly higher run id, concluded `SUCCESS`.
- A newer `SKIPPED` or `NEUTRAL` row never clears it, nor does a row with no run id, another workflow, or an older run.
