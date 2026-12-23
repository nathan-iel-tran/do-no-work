## Why
- `claude-review / review` fails for every T2 PR with no findings, so a red check is normal and a real failure looks like policy.
- The shadow second check reports "read 0/N target files, batch output missing" in 30 of 38 comments. Run 51244330812 (#131) shows `actions/download-artifact` printing "Found 4 artifact(s)", filtering to one, and unpacking it flat into `claude-review-second-batches`, while `second_batch_path` reads `<dir>/claude-review-second-batch-<sha>-<id>/`. One batch means one match, so the per-artifact directory never exists.

## What changes
- The verdict script exits 0 when the only reasons are policy holds (T2, review config changed, human floor). `needs-human` is still applied, `REVIEWED` never. Findings, coverage gaps and errors still exit 1.
- Each batch artifact carries its own `claude-review-second-batch-<sha>-<id>/` directory and the download uses `merge-multiple: true`, so one and many artifacts unpack the same way.
