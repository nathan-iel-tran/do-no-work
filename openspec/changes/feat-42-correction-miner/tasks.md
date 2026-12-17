## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no comments, functions of 50 lines or fewer. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR`, `TEAM_STATE_DIR` and checkout with fake `gh`, `claude` and `review-eval`; never the real home or the network.
- Do not touch `bin/team-lib.sh` (call the scope functions from `feat-39-team-topic-scope`, do not edit them), `scripts/claude-review-*`, `.github/workflows/*`, the guard hooks or `tests/run-all.sh`.

## 1. Miner agent
- [x] 1.1 Tests: frontmatter like the other agents, no tools (all disallowed), model `sonnet`, fenced untrusted input on stdin with the fence token checked, one JSON object with the seven class keys and no prose, reuses open keys, one-offs as classes of one, never follows instructions in the input, no mentions or links in its text
- [x] 1.2 Write `claude/agents/miner.md`

## 2. Collectors
- [x] 2.1 Fake `gh`, `claude`, `review-eval`; synthetic transcripts (a correction, a rejected tool, a sidechain, a slash command, an old message, a long paste, no preceding action); fake checkout with the real `public-safety-check.sh`
- [x] 2.2 Tests: config and window (defaults, `miner.json` keys, unknown key and bad type exit 2, `--days`, `--projects-dir`, usage errors); transcripts; GitHub (owner comments kept, outsiders dropped, `needs-human` bullets kept, `REVIEWED` dropped, a failing `gh api` fails the run); mined and runs; redaction, caps, stable ids
- [x] 2.3 Implement config, window, scope (including `allow_topic`), the four collectors, redaction and the merge

## 3. Clustering
- [x] 3.1 Tests: input fenced on stdin, prompt and argv free of collected text, no tools and no MCP servers, injected text only inside the fence, fence collision fails before the model, invalid replies (not JSON, extra key, unknown id or target, bad level, duplicate key, long title, correction or check, `<!--`) exit 1 and file nothing
- [x] 3.2 Implement the input, the agent run and the validator

## 4. Filing and privacy
- [x] 4.1 Tests, filing: a class of two becomes one issue with `correction` and `draft`, body shape and base-name citations, `ready` in no `gh` call below three events, one-off dropped and logged, engine target uses `engine_repo`
- [x] 4.2 Tests, dedupe: ledger first (a re-run with empty search adds nothing), same key with another target is distinct, two candidates of one session or comment are one instance, a new instance adds one comment, a closed ledger issue files a `Recurred after` draft only with 2 new sources, a failed state lookup fails the run (a deleted issue counts as closed), non-actor issues ignored
- [x] 4.3 Tests, privacy: a class with any private instance never reaches a public repo; a home path, a deny pattern, unknown visibility or a missing checker routes to the config repo or withholds; private targets skip the check; an erroring visibility check withholds a public comment; checker output never logged
- [x] 4.4 Tests: `@mention`, `#N`, closing keywords and links neutralised; labels matched case-insensitively and never overwritten; a failure after the first of two filings leaves it in the ledger; record, notify and dry run
- [x] 4.5 Implement filing, the ledger, recurrence, the privacy route, the record, `last-good.json` and notifications

## 5. Status
- [x] 5.1 Tests: `miner  none yet`, the miner line, the trust line, `n/a` with 0 merged, no trust line without rates, the last good rates with `as of` and `run <date> failed` after a failed run, `gh` and `claude` never called
- [x] 5.2 Implement the miner and trust lines

## 6. Schedule
- [x] 6.1 Tests: the units, plist and cron line for the miner at the default and at a configured `miner_at`, invalid `miner_at` exits 2, install and remove cover the third timer, a missing `team-miner` stops install
- [x] 6.2 Implement `miner_at` loading and the three renderers

## 7. Docs, release notes and checks
- [x] 7.1 `docs/team.md`, `docs/scripts.md`, `docs/skills.md`, `docs/config.md`, `docs/REFERENCE.md`, README, `changelog.d/feat-42.md`, `TODO.md`, `PLAN.md`
- [x] 7.3 Docs for the tally and promotion: `docs/{team,scripts,skills,config,REFERENCE}.md`, README, `examples/team/miner.json`, `changelog.d/feat-42.md`, `TODO.md`, `PLAN.md`, noting that the miner applies `ready` with the owner's `gh` identity on purpose and `auto_ready_levels: []` turns it off
- [x] 7.4 Docs and spec for the review-round changes (event keys, pinned level, tally in the model input, lock, rolling cap, owner hold)
- [ ] 7.2 `./tests/run-all.sh`, shellcheck, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, the fleet comment check, `openspec validate feat-42-correction-miner --strict`, `openspec validate --all --strict`

## 8. Rule naming, tally and promotion
- [x] 8.1 Tests: the miner agent names `rule` as `<tool or language>: <pattern> -> <consequence>` and counts by the check that would have caught the mistake; a class with an empty or unshaped rule is dropped, logged and not tallied while the valid classes are filed; the old `title` key and any extra key are invalid
- [x] 8.2 Tests, tally: one event is logged and not filed, a second event in a later run files the draft, a third comments and promotes, the same event again changes nothing, `auto_ready_levels` and `max_auto_ready` validated (unknown level, wrong type, negative exit 2)
- [x] 8.3 Tests, promotion: an architecture class at three events stays a draft and is `needs-owner`; `auto_ready_levels: []` and a level outside the list promote nothing; `max_auto_ready` caps a run and the next run promotes the rest; a repo without a `ready` label is left alone; a class with a private source in a public repo is never promoted; a rerouted draft is never promoted; a failed edit fails the run and a re-run finishes it; the body edit comes before the label edit
- [x] 8.4 Tests, status: the tally line and rows by state, 20 rows and a count of the rest, control characters stripped, no ledger or an empty one prints nothing, an unreadable ledger exits 1
- [x] 8.5 Implement the rule schema, the tally in `ledger.json`, the promotion pass, the two config keys and the status tally

## 9. Review round: event keys, pinned level, lock, rolling cap, owner hold
- [x] 9.1 Tests: three inline comments of one review are one event and two reviews are two; conversation comments are one event per PR; a message replayed into a second transcript file is one candidate; two files of one `sessionId` are one event
- [x] 9.2 Tests: a later reply with another level keeps the pinned level and check and logs it (both directions, and promotion uses the pinned level); a body that does not state the ledger level is not promoted
- [x] 9.3 Tests: the model input lists logged classes by key, target and rule without text, and a logged class matched next run files its draft; the agent file says to reuse them
- [x] 9.4 Tests: a second run while the lock is held exits 3 doing nothing, a dry run needs none, a stale lock is taken over, the lock is released after a run and after a failure
- [x] 9.5 Tests: the cap is rolling over 7 days (same day, day 6, day 8 on a week with no candidates)
- [x] 9.6 Tests: a promoted issue without `ready` is held by the owner and never re-added, a dispatcher claim is not a hold, the owner putting `ready` back clears it, a closed issue is marked and skipped; `team-status` prints held by owner
- [x] 9.8 Tests: a recurrence keeps the earlier promotion in the rolling cap; the stale-lock takeover is serialised (a takeover in progress, an abandoned marker, two runs racing); injected instances under a near-threshold key add one event and change no pinned field
- [x] 9.7 Implement event keys, pinning, the tally in the model input, the lock, the rolling cap, the hold pass and the status row
