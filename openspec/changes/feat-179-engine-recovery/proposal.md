## Why
The unattended team stalls on its own faults. On 25-27 Dec 2026, five of six runs that ended without a PR failed on an engine or host fault (identity, push credential, protection, stale worktree, 403); #32 and #33 needed the owner to relabel `ready` after fix-101 and feat-173 merged and nothing else was wrong with them. Run #28 did the right thing (the issue was already fixed on main) and had to write `blocked`, so a correct outcome landed on the owner as a failure. The engineer never reads the lessons the librarian writes: `eng_prompt` carries none, though `chief_src_lessons` already selects them per repo. Cost sits only in raw run logs (nine segments, $4.96, none visible in the record or `team-status`), so nothing can stop a bad night.

Factory work, owner-approved 27 Dec 2026. Each item removes a stall seen in the last seven days.

## What Changes
- Requeue once per engine sha. Each attempt records the engine sha it ran under. A run the dispatcher itself failed (a `conclude ... failed` call site) is relabelled `ready` once per engine sha and at most twice per issue ever, when the sha has changed since. Engineer-written `blocked` reasons are never requeued, and a later comment by a `label_actors` login stops it.
- Lessons in the engineer prompt. The run directory gets `lessons.md`: the repo's lessons chosen by the existing selection, capped, inside the existing per-run fence, named in the prompt as untrusted data.
- A `done` result, `{"status":"done","pr":"<url>"}`. The dispatcher checks with `gh`, at zero tokens, that the PR is merged, in the same repo, created after the issue and closes it (its closing issue references include the issue); it then comments with the link, closes the issue and drops `claimed:eng`. Any failed check concludes `failed` with the reason. The eng card's result schema names `done`.
- Cost ledger and daily budget. Each attempt record carries `total_cost_usd`, turns and duration copied from the run log, and one line per attempt is appended to a ledger that outlives garbage collection. New config key `daily_budget_usd` (default 0, no cap): when the day's summed cost reaches it the dispatcher claims nothing new and logs why; runs in flight and resumes keep going. `team-status` prints dollars per day.
- The new logic lives in a new sourced file, `bin/team-recovery-lib.sh`, installed beside `team-lib.sh`; `team-dispatch` gets call sites only.

Out of scope: the scope preflight for free-plan repos, engine-repo dispatch, canary auto-revert, the miner applying `ready`, an automatic mechanic and a replay bench.

## Impact
- Affected specs: `software-team`, `install-sync` (the guard alert list gains `bin/team-recovery-lib.sh`).
- Affected code: `bin/team-recovery-lib.sh` (new), `bin/team-dispatch`, `bin/team-lib.sh` (one config key), `bin/team-status`, `bin/dnw-apply` (alert list), `claude/agents/eng.md`, `examples/team/config.json`, docs, tests.
- Loosens: "the dispatcher never re-applies `ready`" (once per engine sha, twice per issue ever) and "only the owner closes issues" (a verified merged PR newer than the issue).
- `daily_budget_usd` is a cost cap and floor material: a change to it or to the budget check is an owner-merge.
