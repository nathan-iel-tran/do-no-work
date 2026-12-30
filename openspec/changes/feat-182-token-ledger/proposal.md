## Why
- Every token-saving change (a cheaper model for a role, a shorter wait loop, fewer cache rebuilds) is argued from feel. There is no before and after number. Cache that expired while a wait ran (`ci-wait`, an `Agent` call, a sleep) is rebuilt at write price and nobody can say how much that costs.
- The transcripts under `~/.claude/projects` already hold every request's usage. A read-only report over them gives $ per role, cache hit rate, rebuild cost by role, and $ per merged PR.

## What Changes
- New `bin/token-ledger` (Python 3 standard library, one file, installed by the existing `bin/*` glob of both installers).
- It walks main and subagent transcripts, keeps one request per `requestId`, prices them from a price table at the top of the script (list price on the date written; a model with no price is reported as unpriced, never guessed), and classes each cache write as first, miss or incremental.
- `--merged-prs N` or `auto` (counts merged PRs with `gh`, without `AI_AGENT` and `CLAUDECODE`; a gh failure is an error) gives $ per merged PR. `--tsv` adds a day row for a trend file.

## Non-goals
- No billing truth: prices are list price, and a subscription plan is not charged per token.
- It writes no file and sends nothing anywhere.
- No per-tool cost attribution: a regex over shell command strings mis-attributes (quoted arguments, multi-line commands, loops). A shell tokenizer is a follow-up issue.

## Impact
- Touches no hook, deny rule or workflow.
- Specs: new capability `token-ledger`.
- Code: `bin/token-ledger`, `tests/token_ledger_test.sh`, `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-182.md`.
