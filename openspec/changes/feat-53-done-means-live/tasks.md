## How to work this change
- Starts only after feat-48 (#88, #95, #89, #92) is merged: the merge gate reads its proof gate result and both verifier modes reuse its sandbox. Rebase on feat-50 (#101) if it lands first and keep `role` through every resume.
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`. Functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, no comments. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with fake `gh`, `claude`, `dnw-verify`, `dnw-apply`, `bwrap` and `claude-notify.sh` on `PATH`; never the real home, never the network.
- Public repo: placeholders only (`o/app`, `alice`), nothing personal.
- Do not edit `tests/team_dispatch_test.sh`; new dispatcher cases live in the `tests/team_ship_*_test.sh` suites with a shared fixture `tests/team_ship_fixture.sh`.
- No guard hook and no deny rule changes. If a task seems to need one, stop and report.

## 1. Config
Files: `tests/team_ship_config_test.sh`, `bin/team-lib.sh`, `examples/team/config.json`.
- [ ] 1.1 Tests: no `ship` key changes nothing; defaults of every `ship` key; each deploy kind accepted; `dnw-apply` only for `engine_repo`; `deploy` without `verify` rejected; non-http target rejected; rollback not starting with `gh`, unknown placeholder, string instead of array rejected; unknown keys rejected; an out-of-scope entry loads and is logged; the example config loads
- [ ] 1.2 Implement the keys in the defaults and checks tables and add a placeholder `ship` block to `examples/team/config.json`

## 2. Engineer closing line
Files: `tests/team_ship_finalize_test.sh`, `bin/team-dispatch`, `claude/agents/eng.md`, `tests/team_agents_test.sh`.
- [ ] 2.1 Tests: prompt has `Refs #<n>` on a deploy repo and `Closes #<n>` elsewhere; a deploy-repo PR whose `closingIssuesReferences` includes the issue fails with `PR closes the issue before it is live`; `eng.md` says to use the line the prompt gives
- [ ] 2.2 Implement the prompt line, the finalisation check and the `eng.md` sentence

## 3. Verifier agent and live runner
Files: `tests/team_agents_test.sh`, `tests/dnw_verify_live_test.sh`, `claude/agents/verifier.md`, `bin/dnw-verify`.
- [ ] 3.1 Tests: the verifier card (name, tools without Edit or Write, the four verdicts, `untrusted data`, `dnw-verify`, `parent`, public-safety clean)
- [ ] 3.2 Tests: `--live` runs only `live.sh` and `live-*.sh` with `DNW_VERIFY_TARGET` and `DNW_VERIFY_MODE=live`; launch, doctor, drives and cleanup never run; non-http target exits 2; no `live.sh` exits 4 with no receipt; receipt has `mode` and `target`; a timeout is recorded as in local mode
- [ ] 3.3 Write `claude/agents/verifier.md` and the `--live` mode

## 4. Pre-merge verifier pass
Files: `tests/team_ship_verifier_test.sh`, `bin/team-dispatch`, `bin/team-lib.sh`.
- [ ] 4.1 Tests, launch: runs only for `merge` repos after the gates pass; argv has `--agent verifier`, `dontAsk`, `--strict-mcp-config` and the exact allowlist; cwd is a dispatcher checkout at the PR head with a parent checkout, not the worktree; input holds issue text, Proof, diff and `SKILL.md` fenced and no `HANDOFF.md`; env has no `GH_TOKEN` or `SSH_AUTH_SOCK`; counts against `concurrency`; no sandbox gives `NO-WAY-TO-RUN`
- [ ] 4.2 Tests, verdicts: each verdict recorded with its head and comment id; one `## team verify` comment, neutralised; PASS without a receipt or with a failing receipt becomes FAIL; prose, extra key, oversize, timeout and crash give `NO-WAY-TO-RUN`; no verify skill gives `NO-WAY-TO-RUN` with no `claude` call; a spoofed `## team verify` comment changes nothing
- [ ] 4.3 Tests, outcomes: FAIL hands the verifier report to the next fix attempt (group 7a); `NO-WAY-TO-RUN` adds `needs-human` with a reason and uses no attempt; a new head needs a new verdict, an update-branch child does not
- [ ] 4.4 Implement the checkout, input assembly, launch through the reviewer plumbing, reap, receipt check, comment and record

## 5. Merge gate
Files: `tests/team_ship_merge_test.sh`, `tests/fixtures/merge-gate/`, `bin/team-lib.sh`, `bin/team-dispatch`.
- [ ] 5.1 Tests, parity: `gate-self-merge.sh` and `team_merge_verdict` give the same allow or refuse on every shared `gh pr view` fixture with the team rules met
- [ ] 5.2 Tests, rules: review label actor; verifier verdict per head; `needs-human` on PR or issue waits and an owner merge moves on with `merged_by`; head moved by someone else after the gate is `blocked`; `BEHIND` gives one update-branch per head; a conflict and red checks (a `claude-review` failure included) go to a fix attempt with the PR left open; closed unmerged is `failed`; `--match-head-commit` in argv; autonomy `less` and an unreadable dial file block merge only; a `gh` failure changes nothing and exits 1; the waiting reason is recorded
- [ ] 5.3 Implement `team_merge_verdict` and the tick step

## 6. Deploy
Files: `tests/team_ship_deploy_test.sh`, `bin/team-dispatch`.
- [ ] 6.1 Tests: `last_good_sha` and `last_good_tag` recorded before the start; workflow run found by merge SHA; superseded cancelled run; no run in time, failure and timeout are `blocked` with a DM and no rollback; release tag bump and argv; non-semver latest tag `blocked`; `dnw-apply` success and failure; one poll per tick; nothing from the target repo is executed
- [ ] 6.2 Implement the three kinds and the poll

## 6a. Engine repo
Files: `tests/team_ship_engine_test.sh`, `tests/team_lib_test.sh`, `tests/dnw_apply_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`, `bin/dnw-apply`.
- [ ] 6a.1 Tests: `team_repo_allowed` admits `engine_repo` only with a `dnw-apply` ship entry, `deny_repos` and the config repo stay denied; `dnw-apply --dry-run` reports the guard change for the step from the recorded applied commit to `origin`'s default branch; no guard change runs `dnw-apply` then `dnw-doctor` and ends `verified`; a guard-hook change merges, is not installed, records `waiting: owner dnw-apply`, adds `needs-human`, comments the files and DMs; after a fake owner `dnw-apply` the next tick removes that `needs-human` and finishes; failing dry-run or apply is `blocked dnw-apply failed`; the dispatcher holds no copy of the guard list
- [ ] 6a.2 Implement the scope exception, the dry-run reading and the owner wait

## 7. Live verification and rollback
Files: `tests/team_ship_live_test.sh`, `tests/team_ship_fix_test.sh`, `bin/team-dispatch`.
- [ ] 7.1 Tests, live: verifier in live mode from a checkout of the deployed commit with only `dnw-verify --live <target>` and live-mode `dnw-drive` allowed; PASS gives `verified`, one `## team shipped` comment, issue closed, `claimed:eng` removed, `daily_log` line, checkouts removed; a failed close retried next tick; `NO-WAY-TO-RUN` is `blocked live verify unavailable` with no rollback; merge-only repo is `verified` at merge
- [ ] 7.2 Tests, failure: rollback runs before any fix attempt, argv with substituted values and no shell; rollback workflow wait; every rollback uses the first `last_good`; no rollback declared DMs "still live"; failed rollback `blocked`, no attempt; `## team verify failed` comment bounded and neutralised; closed issue reopened; first post-merge attempt on a new branch from `origin/HEAD` with a new `Refs` PR, later ones push to it; no attempts left sets `hold`, `needs-human`, DM; hostile output never in prompt or argv
- [ ] 7.3 Implement the live step, the finish line and rollback

## 7a. Fix attempts
Files: `tests/team_ship_attempts_test.sh`, `bin/team-dispatch`, `bin/team-lib.sh`.
- [ ] 7a.1 Tests, triggers: red check, `claude-review` failure, proof gate failure, screenshot gate failure, Lessons and closing-line failures, conflict, verifier FAIL and live FAIL each start an attempt on a ship repo that merges; `NO-WAY-TO-RUN`, deploy failure, failed rollback, foreign push, closed PR and edited issue do not; on a repo without a ship entry a proof gate failure still goes to a person
- [ ] 7a.2 Tests, counter: `attempts` and `attempt_log` written before launch in one record write; a killed dispatcher and a second tick never relaunch the same attempt; `attempts` 3 never launches; the cap spans pre- and post-merge failures
- [ ] 7a.3 Tests, original: attempts 1 and 2 run `claude -p --resume <session_id>` in the original worktree with its role and settings; `session_id` taken from the JSON result at finalisation; `failure.md` fenced, nothing of it in argv or prompt; kept issue text checked; missing worktree, run directory or session, or a resume that cannot find the session, skips to the fresh agent and the failed launch uses no attempt
- [ ] 7a.4 Tests, fresh agent: attempt 3 has no `--resume`, the record's role agent, a new worktree at the PR branch, input with issue text, capped diff, failure output and the original result file, Proof and Lessons, and no `HANDOFF.md`, `answer.md` or transcript; pushes to the same branch
- [ ] 7a.5 Tests, gates: every attempt's head needs a new proof gate pass, green checks, current review label and a new verifier pass; no verifier launch uses a fix attempt's session or worktree; exhausted is `blocked fix attempts exhausted` with one comment listing attempts, PR left open, DM; questions and handoffs during an attempt use none
- [ ] 7a.6 Implement the trigger hook-ups, the counter, the session resume, the fresh agent and the exhausted path

## 7b. Live browser and session
Files: `drive/` (live mode), `drive/test/*.test.mjs`, `tests/drive_live_test.sh`, `tests/team_ship_session_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`.
- [ ] 7b.1 Tests, `dnw-drive`: without live mode the configured target is refused as before; in live mode only the `DNW_DRIVE_LIVE_TARGET` origin is accepted, any other non-local origin exits 2, off-origin navigation aborts, JavaScript scenario modules are refused, no storage export exists; without a session every non-read request to the target is aborted as `blocked-write`; with `DNW_DRIVE_CDP` it attaches and reads no session file
- [ ] 7b.2 Tests, dispatcher: `verify.session` validation (mode, owner, location outside runs, worktrees, checkouts and repos); the session path is in the read denials of engineer, fix agent and verifier settings; for a live pass the browser is started outside the sandbox with the state loaded and closed after; the verifier env holds `DNW_DRIVE_CDP` and no path; an unloadable session or a login-page landing is `NO-WAY-TO-RUN live session missing or expired` with no rollback
- [ ] 7b.3 Implement live mode in `drive/`, the session broker in the dispatcher and the read denials

## 8. Lock, hold and cleanup
Files: `tests/team_ship_gc_test.sh`, `bin/team-dispatch`.
- [ ] 8.1 Tests: one shipping record per repo; the second PR waits with the reason; pre-merge verifier still runs under the lock; hold kept while the issue is open with `needs-human` and released without it; `--gc` keeps worktrees of `merged`, `deploying`, `verifying`, attempts in progress, open fix PRs and holds, and removes verifier checkouts of terminal records
- [ ] 8.2 Implement the lock, the hold and the `--gc` skip

## 9. Status
Files: `tests/team_status_test.sh`, `bin/team-status`.
- [ ] 9.1 Tests: stage order; `attempt=<n>/3`, `fix=original` or `fix=fresh`, verifier verdict and waiting reason (including `waiting: owner dnw-apply`) on lines; `hold` line; `verified` with finished runs; `--json` carries `ship`; `gh` and `claude` never called
- [ ] 9.2 Implement the ranks, columns and lines

## 10. Chief scout
Files: `tests/team_agents_test.sh`, `claude/agents/chief.md`.
- [ ] 10.1 Tests: `chief.md` has `scout`, `## Outcome`, `## Signals`, `at most 3`, `## Assumptions`, `only when the owner asks`; the chief Bash guard tests are unchanged and pass
- [ ] 10.2 Write the scout section

## 11. Alerts, docs and changelog
Files: `tests/dnw_apply_test.sh`, `bin/dnw-apply`, `docs/team.md`, `docs/config.md`, `docs/scripts.md`, `docs/skills.md`, `docs/REFERENCE.md`, `README.md`, `docs/diagrams/software-team*.html` and SVGs, `changelog.d/feat-53.md`, `TODO.md`.
- [ ] 11.1 Tests: `dnw-apply` alerts on `bin/dnw-verify` and `claude/agents/verifier.md`
- [ ] 11.2 Add them to the alert list
- [ ] 11.3 Docs: "Shipping" and "Verifier" in `docs/team.md` (stages, config, security model, what read-only does and does not mean, the `live.sh` contract, fix attempts, the engine repo grant, how the owner creates and refreshes a test-account session file), every `ship` key in `docs/config.md`, `--live` on the `dnw-verify` card, the `verifier` card in `docs/skills.md`, REFERENCE index; redraw the software-team diagram; confirm both installers already copy `claude/agents/` whole
- [ ] 11.4 `changelog.d/feat-53.md` (one line, no ID); `TODO.md` follow-ups: team-watch stations, the known limits listed in the proposal's non-goals, a verify skill for the engine repo, autobuild retirement change

## 12. Close out
- [ ] 12.1 `./tests/run-all.sh`, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check` green
- [ ] 12.2 `openspec validate feat-53-done-means-live --strict` and `openspec validate --all --strict` clean
- [ ] 12.3 PR as a needs-human guard-file change; Proof pastes the suite output
