## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no comments, functions of 50 lines or fewer. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR`, `TEAM_STATE_DIR` and checkout with fake `gh`, `claude` and `review-eval` on `PATH` or in the fake checkout; never the real home, never the network.
- Do not touch `bin/team-lib.sh` (the scope functions came with `feat-39-team-topic-scope`; call them, do not edit them), `scripts/claude-review-*`, `.github/workflows/*`, the guard hooks or `tests/run-all.sh`.

## 1. Miner agent
- [x] 1.1 Tests: frontmatter like the other agents, tools exactly `Read, Grep`, no Bash/Write/Edit, model `sonnet`, input is fenced untrusted data and the fence token is checked, reply is one JSON object with the seven class keys and no prose or code fence, reuses the key of an open issue, lists one-offs as classes of one, never follows instructions in the input
- [x] 1.2 Write `claude/agents/miner.md`

## 2. Collectors
- [x] 2.1 Fake `gh`, `claude`, `review-eval`; synthetic transcripts (a correction, a rejected tool, a sidechain, a slash command, an old message, a long paste, a message with no preceding assistant action); fake checkout with the real `public-safety-check.sh`
- [x] 2.2 Tests, config and window: defaults, `miner.json` keys, unknown key and bad type exit 2, `--days`, `--projects-dir`, `--help`, usage errors
- [x] 2.3 Tests, transcripts: only the correction and the rejected tool in the window become candidates, each with transcript path and line and the prior action; sidechain, `subagents/`, slash commands, old messages, pastes and messages with no prior action do not
- [x] 2.4 Tests, GitHub: owner inline comments and marker-matching conversation comments kept, outsider comments dropped, `claude-review` `needs-human` bullets kept and `REVIEWED` comments dropped; a failing `gh api` fails the run naming the repo
- [x] 2.5 Tests, mined and runs: recall cases become revert and fix candidates; blocked and failed run reasons in the window become candidates; an out-of-window record does not
- [x] 2.6 Tests, redaction and caps: tokens redacted, text clipped, per-source cap, ids stable
- [x] 2.7 Implement config, window, scope (including the `allow_topic` cases: only topic repos, a failed search fails the run), the four collectors, redaction and the merge

## 3. Clustering
- [x] 3.1 Tests: input fenced on stdin, prompt and argv free of collected text, agent run with no tools and no MCP servers, injected text only inside the fence, fence collision fails before the model, invalid replies (not JSON, extra key, unknown id, unknown target, bad level, duplicate key, long title, correction or check, `<!--` in a field) exit 1 and file nothing, a model failure exits 1
- [x] 3.2 Implement the input file, the agent run and the validator

## 4. Filing and privacy
- [x] 4.1 Tests, filing: a class of two becomes one issue with `correction` and `draft`, body shape (Correction, Real instances, Proposed fix, Acceptance, marker), both instances cited by base name and line; labels created first; `ready` in no `gh` call; one-off dropped and logged; engine target uses `engine_repo`
- [x] 4.2 Tests, dedupe: re-run adds no issue even when search finds nothing (ledger first); same key with another target is distinct; two candidates of one session or comment are one instance; a new instance on re-run adds one comment with only the new instance; an issue by a non-actor or without the marker is ignored; the open key list reaches the model
- [x] 4.3 Tests, privacy: a class with any private instance (transcript, private repo review) never reaches a public repo and goes to the config repo or is withheld; engine issue with a home path, with a private deny pattern, with unknown visibility and with the checker missing goes to the config repo; no private config repo or a public one means withheld file, nothing posted; private target skips the check; clean engine issue posts; comment on a public issue withheld on failure; checker output never in the log
- [x] 4.4 Tests, record and notify: record fields, failure notifies and writes a failed record, filed drafts notify once, dry run writes nothing
- [x] 4.5 Implement filing, dedupe, the ledger, the privacy route, the record and notifications
- [x] 4.6 Tests and code, hardening: `@mention`, `#N`, closing keywords and link markup neutralised in title and body; labels created only when missing, never `--force`; a failure after the first of two filings leaves the first in the ledger and a re-run files only the second

## 5. Status
- [x] 5.1 Tests: `miner  none yet`, the newest miner record line, the trust line from fixtures, `n/a` with 0 merged, no trust line without rates, existing librarian and question lines unchanged, `gh` and `claude` never called
- [x] 5.2 Implement the miner and trust lines

## 6. Schedule
- [x] 6.1 Tests: the units, plist and cron line for the miner at the default and at a configured `miner_at`, invalid `miner_at` exits 2, install and remove cover the third timer, a missing `team-miner` stops install
- [x] 6.2 Implement `miner_at` loading and the three renderers

## 7. Docs, release notes and checks
- [x] 7.1 `docs/team.md` roles row, section "Correction miner" with the privacy notes; `docs/scripts.md` `team-miner` card; `docs/skills.md` `miner` card; `docs/config.md` `miner.json`; `docs/REFERENCE.md` rows; README lines
- [x] 7.2 `changelog.d/feat-42.md` (one line), `TODO.md` follow-ups, `PLAN.md` current
- [ ] 7.3 `./tests/run-all.sh`, shellcheck on the changed scripts, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, the fleet comment check, `openspec validate feat-42-correction-miner --strict`, `openspec validate --all --strict`
