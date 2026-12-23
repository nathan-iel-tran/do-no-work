# Research: factory end-to-end suite

Gathered 22 Dec 2026 and re-mined 23 Dec 2026 against `main` at `cbda760`. That commit includes #126 (feat-56 group 2) and #129 (feat-57, the 500-line PR size check). #125 (fix-47) is still open. Line numbers are for that `main` unless a PR is named. Local runs were on Linux. Run data from the owner's host is described by shape only. No paths, names or content from it are copied here.

## Inventory
What runs in one factory loop, and what tests each piece today.

| Piece | Entry point | Unit suites today | Crosses to |
|---|---|---|---|
| Dispatcher tick: board, trust, claim, spawn, reap, finalise, resume, gc | `bin/team-dispatch` (2380 lines) | `team_dispatch_{,answer,finalise,handoff,question,review}_test`, `team_proof_gate_test`, `team_checks_run_test`, `team_roles_test`, `team_chief_answer_test`, `team_branch_protection_test` | engineer run, reviewer pass, chief-answer pass, GitHub |
| Engineer and designer runs | `claude/agents/eng.md`, `designer.md`, started by `spawn_run` (`bin/team-dispatch:2047-2091`) | argv and env asserted in the dispatch suites; the fake engineer only commits locally (`tests/team_dispatch_fixture.sh:210-216`) | worktree, `result.json`, `gh pr create` |
| Proof gate | `proof_gate` (`bin/team-dispatch:866-901`), comment checker fixture `tests/fixtures/fleet-comment-check/` | `team_proof_gate_test` (154 cases), `team_gate_*_test` | PR comment, run record |
| Reviewer pass | `review_pr` (`bin/team-dispatch:469-505`) | `team_dispatch_review_test` | PR comment |
| Chief-answer pass | `chief_run`, `chief_envelope`, `post_chief_answer` (`bin/team-dispatch:1084-1297`) | `team_chief_answer_test` (own fork of the fixture) | issue comment, resume |
| Librarian | `bin/team-librarian` | `team_librarian_test` (own fakes) | merged PRs, config repo |
| Miner | `bin/team-miner` | `team_miner_test` (own fakes) | run records, draft issues |
| Security auditor | `bin/team-security` | `team_security_test` (own fakes) | repo clones, issues |
| Mechanic | `bin/team-mechanic` | `team_mechanic_test` (own fakes, real engine repo) | run records, engine PR |
| Status and schedule | `bin/team-status`, `bin/team-schedule` | `team_status_test` (tripwire fakes), `team_schedule_test` | run records, units |
| Chief session surface | `claude/hooks/team-chief-context.sh`, `team-chief-write-guard.sh`, `_team_bash_*` (`bin/team-lib.sh:2101-2202`) | `team_hooks_test`, `team_knowledge_test`, `team_agents_test` | none: the chief is a model |

`tests/` holds 85 suites. None of them drives an issue from `ready` to a lesson.

## Fixtures
- `tests/team_dispatch_fixture.sh` (443 lines) is sourced by six suites. It provides:
  - `check`/`eq`/`has`/`lacks`;
  - a fake `gh` (:45-170) and a fake `claude` (:172-243);
  - `new_env` (:295-313), the builders (`add_issue`, `add_events`, `trusted_issue`, `add_pr`, :315-370), `tick` (:374), `wait_run` (:405) and the probes.

  Its remotes are real bare repos under `$FAKE/remotes`, so a real `git push` works. `GIT_ALLOW_PROTOCOL` is exported, and `eng_env: ["FAKE*","GIT_*"]` in `BASE` (:272) passes the fake's variables and git identity into the engineer run.
- Its fake `gh` handles:
  - `search repos` and `search issues`;
  - `issue view`, `issue edit` and `issue comment`;
  - `label` (a no-op);
  - `repo view` and `repo clone`;
  - `pr view`, `pr diff` and `pr comment`;
  - `api graphql`, issue events, contents and rules.

  It does not handle `pr create`, `pr merge`, `issue create`, `issue list`, `repo list`, `search prs`, `api markdown` or `branches/*/protection`. It drops `--jq` (:64) and hard-codes owner `o` (`tests/team_fake_gh_repo.sh:3`). Unknown verbs exit 99 with `fake gh: unhandled` (:168).
- Its fake `claude` needs exactly one positional prompt (:193). It counts the value of `--mcp-config` as a second prompt and exits 64. It has no chief-answer branch.
- `tests/team_checks_fixture.sh` (384 lines, ten suites) defines the same helper names (`check`, `rkey`, `tick`, `rec`, `wt1`...), so it cannot be sourced alongside the dispatch fixture.
- Private forks: `team_chief_answer_test` and `team_roles_test` copy the dispatch fake `gh` almost line for line. `team_roles_test` adds `api markdown`, replayed from `tests/fixtures/proof-render/<cksum>.html`. `team_miner_test` and `team_security_test` each carry a near-identical `repo list`/`issue create` fake. `team_librarian_test`, `team_mechanic_test` and `team_status_test` have their own smaller ones.
- Nothing fakes the DM. The librarian, miner, security auditor and mechanic call `$HOME/.claude/hooks/claude-notify.sh --message`, and their suites drop a logging stub at that path.
- Bash 3.2 habits in the fixtures: `${a[@]+"${a[@]}"}`, `tr` for case, `touch -t`, `find -mmin`, and `date +%s` with `jq todate` instead of `date -d` (`tests/team_status_test.sh:64`). `tests/portability_test.sh` scans every tracked file under `tests/`.

## Real runs
- **R1. Engineer results.** The owner's host holds three engineer run logs from real dispatches. One of them holds two runs, a handoff and its resume, so there are four result envelopes in all. Every one is `claude -p --output-format json` with the same 26 keys: `api_error_status`, `duration_api_ms`, `duration_ms`, `fast_mode_disabled_reason`, `fast_mode_state`, `first_content_frame_ms`, `is_error`, `modelUsage`, `num_turns`, `permission_denials`, `queued_turn_count`, `result`, `result_index`, `safety_stops`, `session_id`, `stop_reason`, `subagent_stats`, `subtype`, `terminal_reason`, `time_to_request_ms`, `total_cost_usd`, `ttft_ms`, `ttft_stream_ms`, `type`, `usage`, `uuid`. All four have `subtype` `success` and `is_error` false, and carry 1 to 4 `permission_denials`, each with `tool_name`, `tool_use_id` and `tool_input`. Costs were $0.36 to $0.98 per run. This settles the shape question feat-48 left open: the plain `json` result carries `permission_denials`, not only `stream-json`.
- **R2. Librarian nights.** The host has six librarian night records. The first five are `failed`, with the reason `config dir ... is not the root of its git repo`. The sixth, after the config dir was moved, is `no-lessons`. The config dir is a symlink into a subdirectory of a larger git repo, so `pwd -P` and `git rev-parse --show-toplevel` differ (`bin/team-librarian:227-234`). `tests/team_librarian_test.sh:505-506` uses a nested directory, not a symlink. It checks neither the night record nor the DM for that case. This is a host configuration problem that the script reports correctly, but it shows that the loop's last step has never filed a lesson on this host.
- **R3. Timing on `main`** (Linux, 12 cores, each suite alone):
  - `team_dispatch_test`: 165 ok in 37.1 s.
  - `team_dispatch_finalise_test`: 84 ok in 36.4 s.
  - `team_proof_gate_test`: 154 ok in 76.6 s.

  A micro-benchmark of the dispatch fixture:

  | Step | Cost |
  |---|---|
  | `new_env` | about 70 ms |
  | first seed remote | about 85 ms |
  | idle tick | about 0.27 s, 1 `gh` call |
  | claim tick | about 1.05 s |
  | finalise tick (result, reviewer, gate) | about 1.7 s |
  | full claim-to-PR cycle | about 2.8 s, 25 `gh` calls, 2 `claude` calls |

  The cost is `team-dispatch` itself, at about 250 process spawns per tick (#125's proposal). The fix-47 proposal measured macOS at about 2.7 times the Linux CPU (3702 suite-seconds against 1381). The miner, security and mechanic unit suites take about 100, 131 and 79 s, so an e2e can afford only a few runs of each.

## Concurrent PRs
- **#125 (fix-47, faster suites).**
  - It removes `fk` and `jarr` from the fixture's fake `gh`, makes `pk` set a global `PK`, and turns `nclaude` and `claude_file` into globs keyed by agent name.
  - It adds `tests/isolation-suites.sh` and shards `test_isolation`. A suite whose text holds the literal `/claude/hooks` becomes "covered" and runs only inside those shards.
  - It edits `SLOWEST_FIRST` lines 19-20 of `tests/run-all.sh`.
  - Names to avoid: `isolation*`, `test_isolation*`.
- **#126 (feat-56 group 2), merged.** On `main` now:
  - `new_env` copies `claude/agents/*.md` into `$HOME/.claude/agents`. Host passes need the card, or they fail with "cannot write the ... pass settings and agent card".
  - The fake `claude` records `--settings`, `--agents` and the reviewer's stdin.
  - The reviewer moves to stdin with `--tools "" --setting-sources ""` and an empty scratch cwd. The chief-answer and librarian passes gain `--setting-sources ""`, `--settings` and `--agents`.
  - It adds `tests/escape_registry_test.sh`, which scans `bin/` only, and `tests/escape_host_pass_test.sh`. The second one wraps the fake `claude` (`mv claude claude.base`).
  - Names to avoid: `escape_*`.
- **#129 (feat-57), merged.** A PR changes at most 500 lines (`bin/pr-size`, CI `pr-size`). `changelog.d/`, `openspec/changes/` and the globs in `.github/pr-size.conf` (which include `tests/fixtures/*`) do not count. So `tests/e2e_fixture.sh` and the suites count, and the 500-line rule in tasks.md is now enforced.
- **Overlap.** #125 edits `bin/team-dispatch`, `bin/team-lib.sh`, the dispatch fixture and the two forks that #126 also edited. GitHub reports #125 as mergeable against the current `main`.
- **The feat-56 groups still to come** change what unit tests see:
  - 3.5 moves `worktrees/<key>` and `runs/<key>.io` to `runs/<key>/{work,in,out}`.
  - 4a adds `TEAM_OUT`.
  - 4c moves push and `gh pr create` to the host.
  - 5d makes `runner: auto` the default and blocks engineer runs on macOS hosts.

## Sourced facts (external)
| # | Fact | Source | Fetched | Confidence |
|---|---|---|---|---|
| W1 | Public-repo `ubuntu-latest` runners have 4 vCPU and 16 GB | https://docs.github.com/en/actions/reference/runners/github-hosted-runners | 22 Dec 2026 | high |
| W2 | `macos-latest` is arm64 M1 with 3 vCPU and 7 GB; its bash is 3.2.57 | same, and https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md | 22 Dec 2026 | high |
| W3 | jq differs by image: 1.7 (Ubuntu 24.04), 1.8.1 (26.04), 1.8.2 (macOS). `ubuntu-latest` is mid-migration | https://github.com/actions/runner-images/blob/main/README.md | 22 Dec 2026 | medium |
| W4 | `gh repo create OWNER/NAME --public --add-readme` makes the first commit on the server | https://cli.github.com/manual/gh_repo_create | 22 Dec 2026 | high |
| W5 | `gh repo delete OWNER/NAME --yes` needs the `delete_repo` scope. `--yes` is ignored without a repo argument. `gh auth refresh -s delete_repo` refuses while `GH_TOKEN` is set | https://cli.github.com/manual/gh_repo_delete | 22 Dec 2026 | high |
| W6 | `gh repo edit OWNER/NAME --add-topic <t>` sets a topic | https://cli.github.com/manual/gh_repo_edit | 22 Dec 2026 | high |
| W7 | Rulesets and branch protection work on public repos on the Free plan. Private repos need Pro, Team or Enterprise | https://raw.githubusercontent.com/github/docs/main/data/reusables/gated-features/repo-rules.md | 22 Dec 2026 | high |
| W8 | `POST /repos/{o}/{r}/rulesets` takes `enforcement`, `conditions.ref_name.include` (`~DEFAULT_BRANCH`) and rules `deletion`, `non_fast_forward` and `pull_request`. `GET /repos/{o}/{r}/rules/branches/{b}` returns the active rules | https://docs.github.com/en/rest/repos/rules | 22 Dec 2026 | high |
| W9 | A new repo's default branch can lag its creation. Poll `repos/{o}/{r}/branches/main` before pushing or adding rules | gh source, `cloneWithRetry` | 22 Dec 2026 | medium |
| W10 | `--max-budget-usd` and `--max-turns` are print-mode flags. The budget is checked after each response, so a run can overshoot by one response. Hitting a limit sets `subtype` `error_max_budget_usd` or `error_max_turns` | https://code.claude.com/docs/en/cli-reference | 22 Dec 2026 | high |
| W11 | The `json` result has `type`, `subtype`, `is_error`, `result`, `session_id`, `total_cost_usd`, `num_turns`, `usage` and `structured_output` with `--json-schema`. An API failure can give `subtype` `success` with `is_error` true | https://code.claude.com/docs/en/headless | 22 Dec 2026 | high |
| W12 | `--bare` skips the claude.ai login and needs an API key | https://code.claude.com/docs/en/headless | 22 Dec 2026 | high |
| W13 | Without `--bare`, `claude -p` runs the cwd project's hooks and `.mcp.json` servers with no trust prompt | https://code.claude.com/docs/en/headless | 22 Dec 2026 | high |
| W14 | `--setting-sources ""` is not documented; only `user,project,local` are listed | https://code.claude.com/docs/en/cli-reference | 22 Dec 2026 | low |
| W15 | Since git 2.38.1, `protocol.file.allow=user` blocks only submodule operations from local paths. Plain clone, fetch and push of a local bare repo are not affected | https://git-scm.com/docs/git-config | 22 Dec 2026 | high |
| W16 | A clone from a local path hardlinks objects by default, so it is cheap. `cp -R` of a repo is not | https://git-scm.com/docs/git-clone | 22 Dec 2026 | high |
| W17 | Process spawn is slower on macOS, and each new executable's first run is assessed by the system. Evidence is indirect | https://bugzilla.mozilla.org/show_bug.cgi?id=1690855 (secondary) | 22 Dec 2026 | low |

## User-supplied
- One reusable harness: a fake `gh` backed by local bare repos, a scriptable fake `claude` per role, clock control and no network. Reuse the existing fixtures.
- The full e2e suite runs in under 3 minutes on `ubuntu-latest` CI, and it runs on macOS too.
- The scenarios to cover:
  - the headline path from `ready` to a librarian lesson;
  - question, handoff and resume;
  - engineer failure and timeout, a bad `result.json`, a denied command;
  - concurrent ticks and the lock, a crash and an idempotent re-tick;
  - chief epics and progress;
  - mechanic repair, the miner and security dry runs, and `team-status`.
- Trust-boundary e2e for the feat-56 escapes on `main`, with placeholders for the later groups.
- A separate opt-in live smoke with real `claude -p` and a throwaway GitHub repo, run by the owner and not by CI.
- Fit after #125 and #126 land (#126 has since merged). Tasks are test-first and about 500 lines per PR at most, with the harness first.

## Inference
- The lifecycle has to be a real sequence of ticks. A tick never waits for the engineer (`spawn_run` backgrounds it, `bin/team-dispatch:2060-2064`), and only the next tick's `reap_all` (:1456-1464) finalises it.
- Clock control without a product change is enough. Day-keyed outputs follow `TEAM_TODAY` (`bin/team-lib.sh:672-685`). Ages are file mtimes (`find -mmin`, `bin/team-dispatch:1423-1427`, `bin/team-lib.sh:470-472`). `team-status` ages compare record stamps with `date +%s`, so a world writes them relative to now. A `date` shim would reach the engineer through the `PATH` allowlist (`bin/team-lib.sh:1386-1387`) while `find -mmin` ignored it.
- The epic flow is model prose (`claude/agents/chief.md:71-83`). The only scripted parts are the dispatcher's `epic` skip (`bin/team-dispatch:1591`), the context hook and the guard. "Chief epic and progress" can only be tested end to end through those inputs, plus the live smoke.
- A scenario's fail-first proof has to be a control run against a mutated copy of the script. The behaviour already exists, so a new scenario passes on its first run.
- Budget arithmetic. About 40 ticks cost about 40 Linux-seconds, so about 140 ticks fit in 180 s with room for the bot runs. Seven suites at about 10 to 40 s each keeps every suite under `TEST_TIMEOUT` on macOS at 2.7 times.

## Recommendations
- Layer one harness over `tests/team_dispatch_fixture.sh`: a front `gh`, a wrapped `claude` with a step queue per role, and `e2e_*` helpers (design D1 to D3).
- Assert only what GitHub and the owner see, and reach worktrees and run dirs through two accessors. Then feat-56 3.5, 4a, 4c and 5d each change one helper, not the scenarios (design D6, D9).
- Use placeholders that fail once their group's marker appears in `bin/` (design D10).
- Keep the live smoke on a public throwaway repo. The ruleset needs it (W7), and the only private-repo option is an unprotected repo (design D11).

## Findings
Gaps found while mining. None is fixed by this change. Each is a follow-up candidate.
1. **Stuck claim.** A tick that dies between `claim_issue` (`bin/team-dispatch:1607-1623`) and `begin_record` (:2149) leaves `claimed:eng` with no record. No kill is needed: if the re-read `issue view` after a successful claim edit fails, `claim_issue` returns with the label on and nothing to undo it (:1614-1617). No later tick reclaims the issue or hands it to a person, because the board skips `claimed:eng` and the resume pass reads only records. `team-status` does not show it. The e2e pins this state (spec: "Tick killed between claim and record", "Re-read fails after the claim edit").
2. **Lock liveness.** The lock is replaced only when its pid is dead and the lock is older than `max_run_minutes` (`bin/team-lib.sh:470-487`). A tick killed with SIGKILL blocks ticks for up to 90 minutes by default, and liveness is a bare `kill -0`, which pid reuse can fool.
3. **Spec drift in `software-team`.**
   - The spec names `.claude/team/result.json` and says "starting `## Lessons`". The code uses the run's `DNW_TEAM_IO/result.json` and an exact `## Lessons` line (`bin/team-dispatch:431-438`).
   - The spec says `team-status` makes no `gh` call. It makes one topic search per owner, and two with `--coverage` and `allow_topic` (`bin/team-status:309`, `bin/team-lib.sh:798-800`). `docs/team.md` says one.
4. **Role proof failure.** A `role:design` run blocked for a missing screenshot records `pr` as `""` and posts no PR comment (`bin/team-dispatch:531-555`), unlike a gate failure.
5. **Finalise never reads PR state.** A PR closed or merged before the next tick is still finalised as `pr`. Only `--gc` reads `state` (`bin/team-dispatch:2289-2294`).
6. **The miss in R2.** The librarian has no test with a symlinked config dir, and none for the record or DM of that failure.
7. **DM promises.** `docs/team.md:225` and `:235` say the owner gets a DM with the mechanic's PR link or failure. Only a `--detach` run sends it (`bin/team-mechanic:818`), so a foreground repair that opens a PR sends none. `team-dispatch` sends no DM on `main` at all (feat-56 4c and 5d add them).
8. **Security dedupe** is by the auditor's own ledger only. An issue filed by hand for the same finding is not seen.
9. **feat-52 scenario wording** says "unlabelled" where the code requires no `ready` label.
10. **Orphaned engineer.** The pid file holds the `team-run` wrapper's pid, not `claude`'s (`bin/team-dispatch:2060-2069`). If the wrapper dies, `reap_one` sees a dead pid and `finalize_run` concludes `run ended without an exit status` (:1410-1411). The `claude` child keeps running and writing in the worktree, and nothing kills it. `kill_tree` runs only on timeout of a live pid (:1434-1437). The e2e pins the orphan (spec: "Engineer wrapper killed").

## Open uncertainties
- **U1.** Whether #125 still merges cleanly when the first e2e PR is rebased onto it. GitHub reports it mergeable against `main` with #126 on 23 Dec.
- **U2.** Whether the front `gh` `pr create` matches real `gh` for a branch pushed from a linked worktree. The engineer runs in `worktrees/<key>`, whose `origin` is the shared clone's. Settle with the live smoke.
- **U3.** Whether an empty `bypass_actors` makes the repo owner subject to the ruleset on a personal repo (W8). The smoke confirms by trying a direct push.
- **U4.** Whether `--max-turns` is accepted by the installed `claude`. It is documented, but not in `--help` on 2.1.336. The smoke uses `--max-budget-usd` only.
- **U5.** Whether `gh search prs --merged-at <day>` reads the day in UTC or local time. The librarian passes the local day before `TEAM_TODAY` (`bin/team-librarian:158-169`), so a merge near midnight may land on the wrong night. The live smoke merges and then runs the librarian for the merge's UTC day, which settles it.
- **U6.** The real seconds of the seven suites on `macos-latest`. The 2.7 times figure comes from whole-run CPU, not from these suites. Each implementation PR's proof shows both OS timings.
