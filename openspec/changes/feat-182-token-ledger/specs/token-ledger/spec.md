## ADDED Requirements

### Requirement: Token ledger report
`bin/token-ledger [--days N] [--since ISO] [--until ISO] [--projects DIR] [--merged-prs N|auto] [--tsv]` SHALL read `<projects>/*/*.jsonl` (role `main`) and `<projects>/*/*/subagents/agent-*.jsonl` (role from `agentType` in the sibling `agent-*.meta.json`, `subagent:unknown` when missing or unreadable), `<projects>` defaulting to `~/.claude/projects`, and only files modified inside the window. It SHALL count one request per `requestId` (else `message.id`) across all files, the older file first, taking the timestamp of the first line and the usage of the last. It SHALL price each request from a price table keyed by model id substring, and SHALL count a request whose model matches no key as unpriced, never priced by guess. It SHALL NOT write a file or send transcript content anywhere.

It SHALL print the window, the total and its split (cache reads, cache writes, output, uncached input); one row per role and model with runs, calls, dollars, dollars by kind, hit rate (read over read, write and input), rebuild dollars, calls per run (p50, p90) and peak context (p50, p90); writes by cause; rebuild dollars by the class of the tool call before the miss and by role; and unpriced requests.

#### Scenario: Duplicate response lines
- **WHEN** two lines carry the same `requestId`
- **THEN** one request is counted, with the last line's usage

#### Scenario: Unpriced model
- **WHEN** a request's model matches no price key
- **THEN** it is listed under unpriced requests and adds nothing to any dollar figure

### Requirement: Cache write classes
A request SHALL be `first` when it is the first of its file, `miss` when the gap to the previous request of the same file exceeds 300 seconds (3600 when the request wrote any 1-hour cache), else `incremental`. For a miss the report SHALL record the class of the last tool call before it: `bash:ci-wait`, `bash:pr-wait`, `bash:gh-watch`, `bash:sleep`, `bash:test-build`, `bash:gh`, `bash:git`, `bash:other`, a tool name, or `user-or-notification`.

#### Scenario: Miss after a wait
- **WHEN** a request follows a `ci-wait` call by more than 300 seconds
- **THEN** its write counts as a miss under `bash:ci-wait`

### Requirement: Dollars per merged PR
With `--merged-prs N` the report SHALL print the total divided by N. With `--merged-prs auto` it SHALL count `gh search prs --merged --author @me --merged-at ">=<since date>" --limit 1000 --json number` run without `AI_AGENT` and `CLAUDECODE` in its environment, and a `gh` failure SHALL exit non-zero with gh's own message and print no report. `--tsv` SHALL add a header and one tab-separated row: day, total, read, write, output, miss, merged PRs.

#### Scenario: gh fails
- **WHEN** `--merged-prs auto` is given and `gh` exits non-zero
- **THEN** `token-ledger` exits non-zero, prints gh's stderr and no merged-PR figure
