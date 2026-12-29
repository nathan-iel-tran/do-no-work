## Context
`team-dispatch` ends every run in `conclude`, which writes the record and hands `failed` and `blocked` to a person. Nothing reads the engine version, the run's cost or the lessons; `done` is not a result. This change adds those four behaviours in a sourced file so the open PRs that edit `team-dispatch` (#220, #226, #227) and `team-lib.sh` (#222, #226) keep their hunks.

## Ideas taken and skipped
Source: the 27 Dec self-improvement review (sections A, B2, B4, D1) and the loop research.

- Taken, A3: lessons reach the engineer, fenced, capped, through the existing selection.
- Taken, A6 (part): each attempt keeps `engine_sha`, status, reason, cost, turns and duration in `attempts[]`.
- Taken, B2: requeue once per engine sha, twice per issue, dispatcher failures only.
- Taken, B4: the `done` result with a zero-token merged-PR check.
- Taken, D1: cost in the record, a ledger, a daily budget, a `team-status` line.
- Taken, research idea 4 (cost in the pass condition): the budget is the cost stop; it is owner-only like the other evaluator paths (idea 3).
- Taken, research idea 8 (a structured exit and a round cap): `done` is the missing exit and the two-per-issue requeue cap is the hard round cap.
- Skipped, A6 archive on gc: the ledger already keeps cost; archiving whole records is a follow-up.
- Skipped, A1, A2, A4, A5, A7, A8: engine-repo dispatch, miner promotion, librarian branch fix, process lessons, miner cadence, eng memory. Other owners or follow-ups.
- Skipped, B1, B3: canary auto-revert and the automatic mechanic.
- Skipped, B5, B6, D3: the scope preflight has its own owner; intake lint is a follow-up.
- Skipped, research ideas 1, 2, 5, 6, 7: replay bench, staged eval, lineage ledger for self-change PRs, lesson counters, friction miner.
- Skipped, C1 and D2: concurrency per repo and the fixed-context cut.

## Decisions

### Engine sha
The sha is the commit `dnw-apply` last recorded in `${XDG_STATE_HOME:-~/.local/state}/do-no-work/applied`: it exists in link and copy mode and names what the timers run. When that file is missing the sha is empty; an attempt with an empty sha, or a tick that cannot read the current one, is never requeued. `begin_record` writes it as `engine_sha` at the start of each attempt so a run that spans an update is judged by the engine it started under.

### Which failures requeue
Only a record whose status is `failed`: every `conclude ... failed` site is raised by the dispatcher (no result, bad result, exit code, timeout, lost pid, launch step, missing lessons). `blocked` is excluded as a class: the engineer writes it, and the dispatcher's own `blocked` conclusions (proof gate, edited text, question cap) judge the work or the owner's input, not the engine. This leaves dispatcher-raised launch blocks (sandbox, App token) out; they need a sha-aware requeue of their own and are listed as a follow-up.

### Requeue is a relabel by the dispatcher's login
The dispatcher removes `needs-human` and adds `ready` with its own `gh` login. The claim path accepts a `ready` label only from a `label_actors` login, so the requeue reads the dispatcher login once per pass and, when it is outside that list, leaves `needs-human` in place, logs an error naming the login and fails the tick. The requeue is recorded before the relabel: a failed relabel spends the attempt, never repeats.

### Skip when a person has spoken
`gh issue view` comments are read for each candidate; any comment after `ended` by a `label_actors` login that does not start with `Team dispatcher: run ` stops the requeue. The dispatcher's own failure comment carries that prefix, and `label_actors` logins are the only ones that can approve work, so a person's answer, a relabel or a deliberate park is respected.

The relabel carries the dispatcher's login, so it would also vouch for text an outsider edited after the owner's approval. Before relabelling, the requeue runs `check_stored_text` against the approved title and body kept in `$RUNS/<key>.approved`; an edit, a rename or a missing approved copy skips the requeue and leaves `needs-human` in place, with the reason logged.

### Lessons reuse
`chief_src_lessons` takes an optional directory (default the chief scratch directory) and keeps its selection, eight files at most, newest `last_verified` first, stale ones dropped, clipped to `CHIEF_CLIP_LESSONS` bytes. The engineer copy is fenced with `fence_into` and the run's existing fence, so `team_fence` and `team_fenced_file` remain the only fence code. The prompt names the file and repeats the untrusted-data sentence used for `issue.md`.

### Done check
`finalize_done` accepts a PR URL in the run's repo (`pr_url_ok`), reads `state`, `createdAt` and `url` with one `gh pr view`, and the issue's `createdAt` and `state` with one `gh issue view`. State must be `MERGED`, the returned URL must still be in the same repo, and the PR must be created strictly after the issue and its `closingIssuesReferences` must list this issue. A closed issue is only commented on and unlabelled. Reopening an issue is free, which bounds a wrong close.

### Cost ledger
Cost is read from the last result object of the attempt's segment of the run log, only when the segment started at or after the record's `started`, so a launch failure never inherits the previous segment's cost. `attempts[]` is upserted by run number; the first insert for a run also appends one line to `$TEAM_STATE_DIR/ledger.ndjson` (`day`, `key`, `run`, `status`, `cost_usd`, `turns`, `duration_ms`, `engine_sha`). The ledger is separate because `gc_one` drops the record when its issue closes. The day is `team_today`.

### Budget check
`recovery_budget_ok` runs once per tick, before the new-issue pass. At or over the cap it logs `daily budget reached: <spent> of <cap> USD on <day>, no new claims` and the pass is skipped. Handoff resumes and chief-answered resumes continue (their issues are already claimed); an owner answer resumes through the new-issue pass and waits and runs in flight are never touched. Spend inside one tick can overshoot by the cost of the claims that tick starts, at most `concurrency` runs.

### Why not edit `conclude`
`conclude` gets one call (`recovery_attempt`) and `finalize_run` one more, because a question or an answer ends a run without `conclude`. The upsert by run number makes the second call harmless.
