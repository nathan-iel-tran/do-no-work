## Approach
Line-level rewrite with awk: only a line matching `uses: <owner>/<name>/.github/workflows/claude-review.yml@<40hex>` or `tools-ref: <40hex>` is touched, so every other byte stays. The result is checked against the original line by line before any write.

## Reads
`gh api -H 'Accept: application/vnd.github.raw'` for the body, a second metadata call for the blob sha. The raw type has no 1 MB cap. An empty body is a hard failure for that repo.

## Branch
`NO-TICKET-review-pin-<short>` is deterministic, so a rerun finds its own branch and PR. Other open `NO-TICKET-review-pin-*` PRs are reported as `stale-pr=<url>`, not closed.

## Tradeoffs
Differing `uses`/`tools-ref` SHAs fail as `lockstep` rather than guessing which is right.
