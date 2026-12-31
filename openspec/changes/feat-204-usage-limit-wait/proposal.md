## Why

feat-204: an engineer run that stops on a usage limit is recorded `failed` and handed to `needs-human`, so it waits for a person even though the limit lifts on its own within hours. In the last 7 days one run did this: the issue was parked a few seconds after the limit had reset and sat for 14 hours until a person relabelled it. The CLI's own result line names the reset time, so the dispatcher can wait for it.

## What Changes

- `bin/team-dispatch`: a run that ended on a usage limit, as the CLI's own final `result` object says (`is_error` true, `api_error` `usage_limit_reached`, `api_error_status` 429) with no result file, is recorded `waiting` instead of `failed`. The issue keeps `claimed:eng`, gets no `needs-human` and no comment, and the worktree is untouched.
- The reset time is read from the `resets <h>[:<mm>]am|pm (<Zone>)` text of that same `result` field. It is the first such clock time after the moment the run exited. A time that is missing, not in that form, in a zone the host does not know, in the past or more than 6 hours after the exit gets a fixed safe wait of 60 minutes from the exit instead. Either way the run resumes no earlier than the chosen time plus 60 seconds.
- A later tick resumes a `waiting` record whose time has come, in the kept worktree (the `keep` resume mode), under the normal claim and approved-text checks.
- At most 6 waits per issue run. The 7th usage limit is recorded `failed` and handed to `needs-human` as before. A wait is not a failed attempt: it does not set `failed`, and a run started from `ready` resets the count.
- `bin/team-status` lists `waiting` runs with the resume time and the wait count.
- `docs/team.md`.

## Non-goals

- No change to the claim, fence or label protocol, the sandbox, the allowlists, the deny rules, tokens or the merge gate.
- No parsing of limit text in any other form (weekly limits with a date, other languages): those take the safe wait.
- No wait for rate-limit errors other than the usage limit.

## Impact

- Touches no guard hook and no deny rule.
- Specs: `software-team` (new requirement; it replaces the "non-zero exit becomes `failed`" clause of Run outcome for this one case, and adds `waiting` to the zero-token status listing).
- Code: `bin/team-dispatch`, `bin/team-status`, `tests/team_dispatch_usage_wait_test.sh`, `tests/team_status_waiting_test.sh`, `tests/team_dispatch_fixture.sh` (a `rawout` fake engineer), `tests/fixtures/team-usage-limit.json`, `docs/team.md`, `docs/scripts.md`, `changelog.d/feat-204.md`.
