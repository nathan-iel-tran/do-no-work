## ADDED Requirements

### Requirement: Token ledger report
`bin/token-ledger [--days N] [--since ISO] [--until ISO] [--projects DIR] [--merged-prs N|auto] [--tsv]` SHALL read `<projects>/*/*.jsonl` (role `main`) and `<projects>/*/*/subagents/agent-*.jsonl` (role from `agentType` in the sibling `agent-*.meta.json`, `subagent:unknown` when missing or unreadable), `<projects>` defaulting to `~/.claude/projects`, and only files modified inside the window. It SHALL count one request per `requestId` (else `message.id`) across all files, the older file first, taking the timestamp of the first line and the usage of the last. It SHALL price each request from a price table keyed by model id substring, and SHALL count a request whose model matches no key as unpriced, never priced by guess. It SHALL NOT write a file or send transcript content anywhere.

A subagent transcript SHALL be recognised by its position under `<projects>` (`<project>/<session>/subagents/agent-*.jsonl`), not by a path substring, so a projects directory whose own path holds a `subagents` component does not change any role.

It SHALL print the window, the total and its split (cache reads, cache writes, output, uncached input); one row per role and model with runs (one per transcript file, per model), calls, dollars, dollars by kind, hit rate (read over read, write and input), rebuild dollars, calls per run (p50, p90), peak context (p50, p90) and mean first-call context of the run on that model; writes by cause; rebuild dollars by the class of the tool call before the miss and by role; and unpriced requests. Percentiles SHALL be nearest rank: the value at rank `ceil(p * n / 100)` of the sorted values.

#### Scenario: Percentiles of few runs
- **WHEN** a row has ten runs of 1, 1, 1, 1, 1, 1, 1, 1, 1 and 20 calls
- **THEN** its p50 and p90 calls per run are both 1

### Requirement: Malformed input is reported, never dropped or a traceback
A transcript line that is not valid JSON SHALL be skipped and counted, and the report SHALL print the count with the count of assistant lines that carry usage but no request id or timestamp; blank lines are not counted. A line that is valid JSON but not an object, a `message` of a user or assistant line that is not an object, a `usage` that is not an object, a token count that is not a number, a request id that is not a string, a model that is not a string or a timestamp that does not parse SHALL exit non-zero with a message naming the file and line and print no report. A `--since` or `--until` that is not an ISO timestamp, a `--since` later than `--until`, a `--days` that is not above 0 and at most 36500, and a `--projects` that is not a directory SHALL be usage errors (exit 2), never a traceback.

#### Scenario: Corrupt line
- **WHEN** a transcript holds a line that is not JSON
- **THEN** the other lines are counted and the report prints one skipped line

#### Scenario: Non-object line
- **WHEN** a transcript line is `[]`
- **THEN** `token-ledger` exits non-zero, names the file and line and prints no report

#### Scenario: Bad window
- **WHEN** `--since yesterday` is given
- **THEN** `token-ledger` exits 2 with a usage message

#### Scenario: Duplicate response lines
- **WHEN** two lines carry the same `requestId`
- **THEN** one request is counted, with the last line's usage

#### Scenario: Unpriced model
- **WHEN** a request's model matches no price key
- **THEN** it is listed under unpriced requests and adds nothing to any dollar figure

### Requirement: Cache write classes
A request SHALL be `first` when it is the first of its file, `miss` when the gap to the previous request of the same file exceeds 300 seconds (3600 when the request wrote any 1-hour cache), else `incremental`. For a miss the report SHALL record the class of the last tool call before it: `bash:ci-wait`, `bash:pr-wait`, `bash:gh-watch`, `bash:sleep`, `bash:test-build`, `bash:gh`, `bash:git`, `bash:other`, a tool name, or `user-or-notification`. A Bash command SHALL be classed by the command it runs, found at the start of the command string or after `;`, `&`, `|` or `(`, optionally behind `VAR=value` words or `env [-C dir]`; the same words inside an argument SHALL NOT count. A subagent whose `meta.json` is missing, unreadable, invalid or without a string `agentType` SHALL have role `subagent:unknown`.

#### Scenario: Miss after a wait
- **WHEN** a request follows a `ci-wait` call by more than 300 seconds
- **THEN** its write counts as a miss under `bash:ci-wait`

#### Scenario: Command word inside an argument
- **WHEN** the last call was `git commit -m 'fix ci-wait'`
- **THEN** the class is `bash:git`

### Requirement: Dollars per merged PR
With `--merged-prs N` the report SHALL print the total divided by N. With `--merged-prs auto` it SHALL count `gh search prs --merged --author @me --merged-at <since day>..<until day> --limit 1000 --json number` (days in UTC, both ends inclusive) run without `AI_AGENT` and `CLAUDECODE` in its environment, and a `gh` failure, or a result at the 1000 limit, SHALL exit non-zero with a message and print no report. The figure SHALL be labelled with those days, not "in window". `--tsv` SHALL add a header and one tab-separated row: day, total, read, write, output, miss, merged PRs.

#### Scenario: Window with an end
- **WHEN** `--merged-prs auto` is given with `--until 2026-01-08` and `--since 2026-01-01`
- **THEN** the gh query carries `--merged-at 2026-01-01..2026-01-08`

#### Scenario: gh fails
- **WHEN** `--merged-prs auto` is given and `gh` exits non-zero
- **THEN** `token-ledger` exits non-zero, prints gh's stderr and no merged-PR figure
