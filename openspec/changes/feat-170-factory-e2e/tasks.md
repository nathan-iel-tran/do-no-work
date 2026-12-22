Eight PRs, in this order. Each is one task group, stays at about 500 changed lines or fewer, and is reviewable alone. Group 1 starts after PRs #125 and #126 are on `main` (design D9). Every group:
- writes its suite or check first and shows it failing;
- runs a mutation control against a world-local copy of the script under test, and names the failing checks in the PR's Proof (design, Test approach);
- runs `./tests/run-all.sh --only 'e2e_*'` and `bash tests/portability_test.sh`, and puts the Linux and macOS seconds from CI in the Proof;
- adds or updates `changelog.d/feat-170.md` (one line, no ID).

A scenario is named by its spec requirement and scenario title.

## 1. Harness (PR 1)
- [ ] 1.1 Write `tests/e2e_harness_test.sh`, failing because `tests/e2e_fixture.sh` does not exist. It checks:
  - `pr create` from a pushed branch writes the PR file with the bare ref's sha, and refuses a branch that was never pushed;
  - an unknown `gh` verb reaches the base fake's exit 99;
  - `--jq` is applied, and the base fake's knob files still work through the front `gh`;
  - the step queue pops `001` then `002` per role and falls through to `claude.base` when empty;
  - `--mcp-config <file>` does not exit 64;
  - the envelope's key set equals research.md R1's;
  - `e2e_offline` fails on a `curl` call and on an `unhandled` line;
  - `e2e_work_dir` and `e2e_run_io` return the fixture's paths.
- [ ] 1.2 Add `tests/e2e_fixture.sh`: source `tests/team_dispatch_fixture.sh`, then add the e2e layer.
  - The front `gh` (design D2): `pr create`, `pr diff` from the remote, `--jq`, `repo view --json visibility`. Put the bare-repo helpers in `tests/team_fake_gh_repo.sh`.
  - The `claude` wrapper with the step queue (design D3), and the `eng` steps `edit`, `branch`, `commit`, `push`, `pr`, `ship`, `result`, `exit` and `hang`.
  - `e2e_merge_pr`, `e2e_backdate`, `e2e_offline`, `e2e_work_dir`, `e2e_run_io`, and `e2e_hook_path` with the notify stub.
  - A world helper `e2e_world` that wraps `new_env` and copies the other `bin/team-*` scripts into the world.
- [ ] 1.3 Add `e2e_harness` to `SLOWEST_FIRST` in `tests/run-all.sh`, after the `team_*` entries and away from #125's lines. Check that `tests/ci_discovery_test.sh` and `tests/run_all_test.sh` pass unchanged.
- [ ] 1.4 `docs/operations.md`, in the tests section: what the e2e suites are, `./tests/run-all.sh --only 'e2e_*'`, and the 180 s budget.

## 2. Lifecycle suite (PR 2)
- [ ] 2.1 Write `tests/e2e_lifecycle_test.sh` with the scenarios below, failing on the missing librarian steps and config remote.
  - Issue to lesson: "Ready to lesson", "Status and cleanup after the loop".
  - Reviewer pass only without CI review: "Repo with CI review", "Reviewer fails".
  - Proof gate failure and a fresh run: "Narration comment, then a clean rerun".
  - Designer run with screenshot proof: "Screenshot present", "Text-only proof".
- [ ] 2.2 Harness additions:
  - the config repo with a bare remote `o/team-config` in `e2e_world`;
  - `search prs --merged-at` in the front `gh`;
  - `api markdown`, replayed from `tests/fixtures/proof-render/` (with no new captures unless `PROOF_REGEN=1` was run by hand);
  - the `librarian` steps `lesson` and `result`, the `reviewer` step `review`, and the `designer` steps (`ship` with a Proof image).
- [ ] 2.3 Add the mutation control for two scenarios, and the `SLOWEST_FIRST` line.

## 3. Question suite (PR 3)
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
- [ ] 3.3 Add the mutation control and the `SLOWEST_FIRST` line.

## 4. Failure suite (PR 4)
- [ ] 4.1 Write `tests/e2e_failure_test.sh`, failing on the missing `deny` step.
  - Engineer failure is handed to a person once: "Engineer exits 3".
  - Bad result file: "Each bad result".
  - Denied command is visible end to end: "pnpm denied".
  - Engineer timeout: "Hanging engineer".
  - Untrusted approval starts nothing: "Outsider and late edit".
- [ ] 4.2 Harness addition: the `eng` step `deny <tool> <input>`, which puts a `permission_denials` entry with `tool_name`, `tool_use_id` and `tool_input` into the envelope (research.md R1).
- [ ] 4.3 Add the mutation control and the `SLOWEST_FIRST` line.

## 5. Recovery suite (PR 5)
- [ ] 5.1 Write `tests/e2e_recovery_test.sh`, failing on the missing delay knob.
  - Concurrent ticks and the lock: "Two ticks at once".
  - Concurrency cap: "Three issues, two slots".
  - Crash mid-run and an idempotent re-tick: "Engineer wrapper killed", "Dispatcher killed while the engineer works", "Record without a pid file".
- [ ] 5.2 Harness additions:
  - a front `gh` delay knob that holds one named verb until a release file appears. Polling is 0.1 s and the wait is bounded, so a hung test fails rather than hangs.
  - `e2e_kill_wrapper <key>`, which sends SIGKILL to the `team-run` wrapper and not to the engineer.
- [ ] 5.3 Add the mutation control and the `SLOWEST_FIRST` line. Confirm with `JOBS=1` and the default `JOBS` that no world leaves a live process behind (`pgrep -f` on the world's dir is empty at exit).

## 6. Bots suite (PR 6)
- [ ] 6.1 Write `tests/e2e_bots_test.sh`, failing on the missing mechanic and miner steps.
  - Chief epics and progress inputs: "Epic with two children".
  - Mechanic repairs a failing bot: "Two runs with no result file", "Outside cause".
  - Miner and security dry runs: "Dry runs after a week of runs", "Miner files a draft".
  - team-status after the loop: "Mixed world", "Schedule rendered".
- [ ] 6.2 Harness additions:
  - `issue create`, `issue list`, `label list` and `repo list` in the front `gh`;
  - the `miner` and `security` step `reply`, and the `mechanic` step `repair`;
  - the engine checkout builder (design D7). If the builder passes 20 lines, extract it from `tests/team_mechanic_test.sh` into `tests/team_engine_fixture.sh` in this PR, with the `ok` count of `team_mechanic_test` unchanged (sorted `ok` diff against `main` in the Proof).
- [ ] 6.3 Add the mutation control and the `SLOWEST_FIRST` line. If the group passes 500 lines, split it into 6a (epic, status, schedule) and 6b (mechanic, miner, security) as two PRs.

## 7. Trust suite and placeholders (PR 7)
- [ ] 7.1 Write `tests/e2e_trust_test.sh`, failing on the missing `plant` step and `e2e_pending`.
  - Host passes load no setting sources: "Planted Stop hook and MCP server". This includes the control run that does fire the canary, so the absence of the canary means something.
  - Reviewer reads the diff on stdin: "Diff on stdin".
  - Trusted reads survive a poisoned clone: "Poisoned clone, then a question".
  - Planted git config and hostile issue text: "core.fsmonitor planted before a handoff", "Fence in the issue body".
  - Placeholders tied to later feat-56 groups: "Group not landed", "Group landed, placeholder stale".
- [ ] 7.2 Harness additions:
  - the `eng` step `plant <file> <content>`;
  - in the `claude` wrapper, firing a planted `Stop` hook or `.mcp.json` command only when `--setting-sources` is not `""`;
  - `e2e_pending <group> <cases> <marker>`, with the marker table in design D10.
- [ ] 7.3 Add the mutation control for the reviewer stdin scenario: a world copy of `team-dispatch` that passes `--add-dir` must fail "Diff on stdin". Add the `SLOWEST_FIRST` line.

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
  - the merge and the librarian;
  - the guarded delete in a trap, and the `PASS`/`FAIL` report.
- [ ] 8.3 The owner runs `DNW_LIVE_SMOKE=1 ./tests/live/factory_smoke.sh --owner <login>` once. The PR's Proof holds the report lines, with the repo name and the cost. It also records the answers to research.md U2 to U5.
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
