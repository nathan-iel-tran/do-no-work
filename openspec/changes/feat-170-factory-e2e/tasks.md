Eight PRs, in this order. Each is one task group and is reviewable alone. Each also passes the 500-line `pr-size` check from feat-57: run `pr-size local` before opening it. Group 1 starts once PR #125 is on `main`; #126 already is (design D9). Every group:
- writes its suite or check first and shows it failing;
- runs a mutation control against a world-local copy of the script under test, and names the failing checks in the PR's Proof (design, Test approach);
- runs `./tests/run-all.sh --only 'e2e_*'` and `bash tests/portability_test.sh`, and puts the Linux and macOS seconds from CI in the Proof;
- adds or updates `changelog.d/feat-170.md` (one line, no ID).

A scenario is named by its spec requirement and scenario title.

## 1. Harness (PR 1)
- [x] 1.1 Write `tests/e2e_harness_test.sh`, failing because `tests/e2e_fixture.sh` does not exist. It checks:
  - `pr create` from a pushed branch writes the PR file with the bare ref's sha, and refuses a branch that was never pushed;
  - an unknown `gh` verb reaches the base fake's exit 99;
  - `--jq` is applied, and the base fake's knob files still work through the front `gh`;
  - the step queue pops `001` then `002` per role and falls through to `claude.base` when empty;
  - `--mcp-config <file>` does not exit 64;
  - the envelope's key set equals research.md R1's;
  - `e2e_offline` fails on an unhandled `gh` call, a `curl` call to another host, a `wget` call, a hold past its bound and a remote that is not a local path, and its output names each one;
  - an open PR's head follows a later push, and a held call exits 96 when its world is removed;
  - `e2e_work_dir` and `e2e_run_io` return the fixture's paths;
  - a queued `eng` step runs inside an engineer started by a real `spawn_run`, under `env -i` (spec: "Queued step runs inside a real engineer start");
  - a hold writes `entered`, returns on `release`, and fails `e2e_offline` after its bound, with `FAKE_E2E_HOLD_SECONDS=1` (spec: "Hold and release");
  - one `pr create` gives `ncalls 'pr create'` 1, and one passed-through `issue view` gives one line (spec: "Front-handled calls are logged once").
- [x] 1.2 Add `tests/e2e_fixture.sh`: source `tests/team_dispatch_fixture.sh`, then add the e2e layer. All harness state goes under `$FAKE/e2e/` (bin, script queues, `steps.sh`, holds, logs), because `$FAKE` is the only harness variable the engineer's `env -i` start keeps (design D2, D3).
  - The front `gh` (design D2): `pr create`, `pr diff` from the remote, `--jq`, `repo view --json visibility`. Put the bare-repo helpers in `tests/team_fake_gh_repo.sh` (not done: that file is held by open PRs, so the helpers are in the front `gh` itself).
  - The `claude` wrapper with the step queue (design D3), and the `eng` steps `edit`, `branch`, `commit`, `push`, `pr`, `ship`, `result`, `exit` and `hang <name>`.
  - The holds (design D3): `e2e_hold <verb pattern> <name>` in the front `gh` (the `--after` form is not built), `hang <name>`, and `e2e_wait_entered <name>`. Each has a 120 s default bound, overridden by `FAKE_E2E_HOLD_SECONDS`.
  - The front `gh` call log (design D2): one base-format `calls.log` line for each call it answers itself, and none for a call it passes through.
  - `e2e_merge_pr`, `e2e_backdate`, `e2e_offline`, `e2e_work_dir`, `e2e_run_io` and the notify stub (`e2e_notifications` reads it; the `e2e_hook_path` helper was not built).
  - A world helper `e2e_world` that wraps `new_env` and copies the other `bin/team-*` scripts into the world (so far `team-librarian` and `team-status`).
  - Also built here: the outage switch `e2e_api_down` and `e2e_api_up`, the chief guard helpers `e2e_chief` and `e2e_chief_write`, and `e2e_cfg`.
- [x] 1.3 No `SLOWEST_FIRST` entry: `tests/run-all.sh` no longer has the list (suites order from `tests/suite-seconds*.txt`, default 5 s, held by other PRs). Checked that `tests/ci_discovery_test.sh`, `tests/run_all_test.sh` and `tests/run_all_parts_test.sh` pass unchanged.
- [x] 1.4 `docs/operations.md`, in the tests section: what the e2e suites are, `./tests/run-all.sh --only 'e2e_*'`, and the 180 s budget.

## 2. Lifecycle suite (PR 2)
- [x] 2.1 Write `tests/e2e_lifecycle_test.sh` with the scenarios below, failing on the missing librarian steps and config remote (done in PR 1, with `team-status --json` at the running, question and pr stages added).
  - Issue to lesson: "Ready to lesson", "Status and cleanup after the loop", "Config dir not repo root".
  - Proof gate failure and a fresh run: "Narration comment, then a clean rerun".
- [ ] 2.1b Add the remaining lifecycle scenarios to the suite.
  - Reviewer pass only without CI review: "Repo with CI review", "Reviewer fails".
  - Designer run with screenshot proof: "Screenshot present", "Text-only proof".
- [x] 2.2 Harness additions done in PR 1:
  - the config repo with a bare remote `o/team-config` in `e2e_world`;
  - `search prs --merged-at` in the front `gh`;
  - the `librarian` steps `lesson` and `counts` (the design's `result`).
- [ ] 2.2b Harness additions still to do:
  - `api markdown`, replayed from `tests/fixtures/proof-render/` (with no new captures unless `PROOF_REGEN=1` was run by hand);
  - the `reviewer` step `review`, and the `designer` steps (`ship` with a Proof image).
- [ ] 2.3 Add the mutation control for two scenarios (PR 1 holds the mutation table for its own scenarios).

## 3. Question suite (PR 3)
- [x] 3.0 Done in the first PR with the failure suite: `tests/e2e_question_test.sh` (chief answers and the engineer resumes, chief escalates and the owner answers with an outsider ignored, chief off, question post fails once, with one known engine fault pinned by `known_fault`) and `tests/e2e_failure_test.sh` (empty queue, rate limits and a 502 then recovery, hostile text, four known engine faults pinned by `known_fault`). Every injected fault is checked for evidence that it fired (the fake's `faults.log` through `e2e_nfaults`, or the engine's own reason text), beside its outcome, and each pin's own comparison holds that evidence, so a pin passes only when its named fault is what happened. Still open below: handoff, cap, edits while parked, bad chief replies, timeout, and the "Question label left on" scenario.
- [ ] 3.1 Write `tests/e2e_question_test.sh`, failing on the missing chief-answer steps.
  - Question answered by the chief: "Chief answers, engineer resumes and ships".
  - Question escalated and answered by the owner: "Owner answer, outsider ignored", "Question label left on".
  - Handoff and resume before new work: "Handoff resumes first", "Handoff without HANDOFF.md".
  - Question cap and edits while parked: "Third question", "Edited while parked".
  - Chief reply malformed or slow: "Extra key", "Timeout" (the suite's only `chief_answer_seconds: 1` case).
- [ ] 3.2 Harness additions:
  - the `eng` steps `question`, `handoff` and `blocked`;
  - the `chief-answer` steps `answer`, `escalate`, `reply` and `hang`, with `structured_output` in the envelope;
  - `repo view --json visibility` answering `PUBLIC` or `PRIVATE` per world.
- [ ] 3.3 Add the mutation control.

## 4. Failure suite (PR 4)
- [ ] 4.1 Write `tests/e2e_failure_test.sh`, failing on the missing `deny` step.
  - Engineer failure is handed to a person once: "Engineer exits 3".
  - Bad result file: "Each bad result".
  - Denied command is visible end to end: "pnpm denied".
  - Engineer timeout: "Hanging engineer".
  - Untrusted approval starts nothing: "Outsider and late edit".
- [ ] 4.2 Harness addition: the `eng` step `deny <tool> <input>`, which puts a `permission_denials` entry with `tool_name`, `tool_use_id` and `tool_input` into the envelope (research.md R1).
- [ ] 4.3 Add the mutation control.

## 5. Recovery suite (PR 5)
- [ ] 5.1 Write `tests/e2e_recovery_test.sh`, failing on the missing `e2e_kill_wrapper` and `e2e_kill_tick`. Every scenario orders its processes with holds and `e2e_wait_entered`, never with a sleep.
  - Concurrent ticks and the lock: "Two ticks at once".
  - Concurrency cap: "Three issues, two slots".
  - Crash mid-run and an idempotent re-tick: "Engineer wrapper killed" (asserts the orphaned `claude` child is still alive, then kills it), "Tick killed between claim and record", "Re-read fails after the claim edit", "Dispatcher killed while the engineer works", "Record without a pid file". The stuck-claim and orphan checks pin today's behaviour, and each check names the research.md finding it pins. The fix for either finding must flip its check.
- [ ] 5.2 Harness additions:
  - the `--after <line>` form of `e2e_hold`, not built yet: the two spec scenarios that set a hold with `--after` ("Tick killed between claim and record", "Dispatcher killed while the engineer works") stay open until it is;
  - `e2e_kill_wrapper <key>`, which sends SIGKILL to the pid in `runs/<key>.pid` (the `team-run` wrapper) and not to `claude`;
  - `e2e_kill_tick <pid>`, which sends SIGKILL to a backgrounded tick and its held `gh`;
  - `e2e_reap_world`, which at world exit releases every hold and kills any process whose command line names the world's dir.
- [ ] 5.3 Add the mutation control. Confirm with `JOBS=1` and the default `JOBS` that no world leaves a live process behind (`pgrep -f` on the world's dir is empty at exit).

## 6. Bots suite (PR 6)
- [ ] 6.1 Write `tests/e2e_bots_test.sh`, failing on the missing mechanic and miner steps.
  - Chief epics and progress inputs: "Epic with two children".
  - Mechanic repairs a failing bot: "Two runs with no result file", "Outside cause".
  - Miner and security dry runs: "Dry runs after a week of runs", "Miner files a draft". The world seeds its own `blocked` and `failed` runs and takes nothing from another scenario.
  - team-status after the loop: "Mixed world", "Schedule rendered".
- [ ] 6.2 Harness additions:
  - `issue create`, `issue list`, `label list` and `repo list` in the front `gh`;
  - the `miner` and `security` step `reply`, and the `mechanic` step `repair`;
  - the engine checkout builder (design D7). If the builder passes 20 lines, extract it from `tests/team_mechanic_test.sh` into `tests/team_engine_fixture.sh` in this PR, with the `ok` count of `team_mechanic_test` unchanged (sorted `ok` diff against `main` in the Proof).
- [ ] 6.3 Add the mutation control. If the group passes 500 lines, split it into 6a (epic, status, schedule) and 6b (mechanic, miner, security) as two PRs.

## 7. Trust suite and placeholders (PR 7)
- [ ] 7.1 Write `tests/e2e_trust_test.sh`, failing on the missing `plant` step and `e2e_pending`. Also add the wrapper canary check to `tests/e2e_harness_test.sh` (spec: "Setting-sources canary in the wrapper").
  - Host passes load no setting sources: "Planted Stop hook and MCP server", asserted on argv and on the `--settings` and `--agents` files only. The fake loads nothing, so a missing canary in this suite would prove nothing. The real canary runs in the live smoke (8.2).
  - Reviewer reads the diff on stdin: "Diff on stdin".
  - Trusted reads survive a poisoned clone: "Poisoned clone, then a question".
  - Planted git config and hostile issue text: "core.fsmonitor planted before a handoff", "Fence in the issue body".
  - Placeholders tied to later feat-56 groups: "Group not landed", "Group landed, placeholder stale".
- [ ] 7.2 Harness additions:
  - the `eng` step `plant <file> <content>`;
  - in the `claude` wrapper, firing a planted `Stop` hook or `.mcp.json` command only when `--setting-sources` is not `""`. This is used only by the harness self-test;
  - `e2e_pending <group> <cases> <marker>`, with the marker table in design D10.
- [ ] 7.3 Add the mutation control for the reviewer stdin scenario: a world copy of `team-dispatch` that passes `--add-dir` must fail "Diff on stdin".

## 8. Live smoke and docs (PR 8)
- [ ] 8.1 Write a check in `tests/e2e_harness_test.sh`, failing until 8.2 lands. It covers:
  - Opt-in live smoke: "Not opted in" and "Never discovered";
  - `tests/live/factory_smoke.sh --help` printing the command;
  - no `factory_smoke` in `tests/run-all.sh --list`;
  - the delete guard refusing a repo name without the `dnw-smoke-` prefix. The guard is a function called with a fake `gh`, so no network is used.
- [ ] 8.2 Add `tests/live/factory_smoke.sh` per design D11. Its parts:
  - preflight;
  - the throwaway repo with its topic and ruleset;
  - the scratch team;
  - the lifecycle;
  - the optional `--question` round;
  - the merge and the librarian, with the setting-sources canary committed into the scratch config repo and the bounded control call (spec: "Setting-sources canary against the real claude");
  - the guarded delete in a trap, and the `PASS`/`FAIL` report.
- [ ] 8.3 The owner runs `DNW_LIVE_SMOKE=1 ./tests/live/factory_smoke.sh --owner <login>` once. The PR's Proof holds the report lines, with the repo name and the cost. It also records the canary result (`PASS` or `INCONCLUSIVE`) and the answers to research.md U2 to U5.
- [ ] 8.4 Docs:
  - `docs/operations.md`: the live smoke command, its one-time `gh auth refresh -s delete_repo`, its cost range, and that CI never runs it.
  - `docs/team.md`: a pointer under Files.
- [ ] 8.5 Measure the whole e2e budget on both OSes from the CI table, and put the seven rows in the Proof. If the Linux sum passes 180 s, cut scenarios that repeat a unit case before merging.
- [ ] 8.6 `openspec validate feat-170-factory-e2e --strict` and `openspec validate --all --strict`. Tick every task.

## 9. Follow-ups owned by later feat-56 groups (not PRs of this change)
Each lands in the feat-56 group's own PR, which `e2e_pending` forces by failing once the group's marker is in `bin/`:
- 3.5: change `e2e_work_dir` and `e2e_run_io` to `runs/<key>/work` and `runs/<key>/in` or `out`. Replace the group-3 placeholder with the own-clone git config scenarios (escape cases 1 to 5 and 8).
- 4a, 4b and 4c: the `eng` steps write the bundle into `$TEAM_OUT`, and the `pr` step stops pushing. Replace the placeholders for escape cases 9, 10, 11, 21, 22 and 26 with world scenarios.
- 4d: replace the placeholder for escape case 25 with a screenshot upload scenario.
- 5a, 5b and 5d: a recording passthrough fake for `bwrap` and `systemd-run` in the harness. Replace the placeholders for escape cases 13, 14, 15, 16, 18 (resume half), 19, 23 and 24. The live `bwrap` cases print `skip (no bwrap)` where `bwrap` is missing.
- 6 and 8: replace the librarian copy placeholder and the escape case 17 placeholder.
