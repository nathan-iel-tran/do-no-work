# Design: factory end-to-end suite

Evidence: [`research.md`](research.md) holds the inventory, the real runs, the timing measurements, the external facts and the findings. Line references are to `main` at `169602b`. `D` = `bin/team-dispatch`, `L` = `bin/team-lib.sh`, `F` = `tests/team_dispatch_fixture.sh`, `R` = `tests/team_fake_gh_repo.sh`.

## Context
A tick never waits for the engineer. `spawn_run` starts it in the background (D:2055-2059), and only the next tick's `reap_all` finalises it (D:2371, D:1452-1460). The resume pass then runs before the new-issue pass (D:2268-2270). So every e2e scenario is a sequence of real ticks with real background runs: `tick`, wait for the run's `.exit` file and a dead pid, `tick` again. The fixture already does this (`tick`, `wait_run`, F:367-398). What is missing is everything between the ticks that a real engineer, GitHub and the other bots would do.

## Goals
- Drive the real `bin/team-*` scripts, unmodified, through whole flows in one throwaway world: one `HOME`, config, state dir and fake GitHub.
- Assert only what the owner and GitHub can see: labels, comments, PRs, run records, `team-status` lines, files on the config repo. Engineer argv and internal paths are touched only through harness accessors.
- Keep each scenario to about 10-25 lines, using the shared harness.
- Stay inside the CI budget on `ubuntu-latest` and `macos-latest`, with no network.

## Decisions

### D1. Layer over `tests/team_dispatch_fixture.sh`; do not fork it
`tests/e2e_fixture.sh` sources `team_dispatch_fixture.sh`. It reuses `check`/`eq`/`has`, `new_env`, the issue, event and PR builders, `tick`, `wait_run`, the probes (`labels_of`, `rec`, `comments`, `claude_file`) and the bare-remote seed (`build_seed_remote`, `mk_remote`, F:275-288). It adds its own helpers under an `e2e_` prefix only.
- Rejected: a new standalone fixture. That would be a fourth fork of the dispatch fakes, after `team_chief_answer_test`, `team_roles_test` and the fixture itself (research.md, Fixtures).
- Rejected: editing the fixture's fake `gh` and `claude` in place. Six suites source it, and both open PRs #125 and #126 edit it. Keeping out of its internals avoids conflicts and keeps the unit suites' behaviour unchanged.
- Rejected: `tests/team_checks_fixture.sh`. It defines the same helper names (`check`, `rkey`, `tick`, `rec`...), so the two cannot both be sourced, and it has no `pr diff`, search or reviewer path.

### D2. A front `gh` backed by the local bare remotes
The harness puts `$E2E/bin` ahead of the fixture's `$FAKEBIN` on `PATH`. Its `gh` handles a short list of verbs and `exec`s the base fake for everything else, so every knob file the unit suites use (`edit_fail_<k>`, `search_fail`...) still works. The bare-repo logic goes into `tests/team_fake_gh_repo.sh`, the library that already answers `repo view` and `api repos/o/...` from `$FAKE/remotes/<o>__<r>.git` (R:3-53) and that four fakes source. Verbs:
- `pr create [-R <repo>] [--head <branch>] [--base <b>] --title <t> --body-file <f>|--body <b>`. The repo comes from `-R` or the cwd's `origin` (a bare path, since `gh repo clone` is a real `git clone`, F:117), and the head from `--head` or the current branch. It refuses a branch that is not on the bare remote, as GitHub does. It writes `$FAKE/gh/prs/<o>__<r>__<n>.json` with `number`, `url`, `title`, `body`, `headRefName`, `headRefOid` (the bare ref's sha), `baseRefName`, `isCrossRepository: false`, `state: OPEN` and `createdAt`, and prints the URL. Numbers come from a sequence file shared with issues. This one verb serves both today's engineer, which pushes and opens its own PR (`claude/agents/eng.md` section 3), and the feat-56 4c host, which does both itself.
- `pr diff <url>`: `git diff <base>...<head>` in the bare remote when no `.diff` file was seeded.
- `pr view`: served by the base fake from the same file (F:122-125). The harness keeps `headRefOid` in step when a branch is pushed again.
- `search prs --merged-at <day> --owner <o>`: the PR files with `state: MERGED` and that `mergedAt` day, for the librarian (`bin/team-librarian:270`).
- `issue create`, `issue list`, `label list`, `repo list --json ...`: for the miner and security auditor, with the shapes their own suites' fakes answer (`tests/team_miner_test.sh:63-137`, `tests/team_security_test.sh:66-136`).
- `repo view <r> --json visibility`, and `--jq` applied to any answer. The base fake drops `--jq` (F:64), but the chief-answer visibility check (D:1164) and `team_read_trusted` (L:2374-2410) need it.
- `e2e_merge_pr <repo> <n>` is a helper, not a verb. It fast-forwards or merges the bare `main` to the PR head, sets the PR `MERGED` with `mergedAt` set to the day before `TEAM_TODAY`, and closes the issue the body names with `Closes #<n>`. This is the step GitHub and the owner do between the dispatcher and the librarian.

Every unknown verb still ends in the base fake's `fake gh: unhandled` with exit 99 (F:168). The harness turns any such line into a failing check (D5).

### D3. A scriptable fake `claude`, one step queue per role
The harness moves the fixture's fake to `claude.base` and installs a wrapper. This is the pattern `tests/escape_host_pass_test.sh` uses in #126. The wrapper reads `--agent <role>` and pops the next script from `$E2E/script/<role>/` (files `001`, `002`... queued by `e2e_queue <role> <step>...`). It then runs the steps with the role's real environment and cwd. With no script queued it falls through to `claude.base`, so the old `FAKE_CLAUDE_MODE` modes keep working. It records argv, prompt, cwd, env, stdin, `--settings` and `--agents` as the base does, so the `claude_file` probes work for every role. It accepts every flag the real call sites pass: `--mcp-config` and `--strict-mcp-config` (which the base fake counts as a second prompt, F:184-191), `--json-schema`, `--max-turns`, `--tools ""`, `--setting-sources ""`.

Steps live in `tests/e2e_fixture.sh`. Composite steps keep scenarios short.

| Role | Steps |
|---|---|
| `eng`, `designer` | `edit <path> <text>`, `branch <name>`, `commit <msg>`, `push`, `pr <title> <lessons>` (writes `pr-body.md` with `Closes #<n>`, a `## Proof` and a `## Lessons`, runs `gh pr create`, writes `result.json` `pr`), `ship <path> <text> <lessons>` (branch, edit, commit, push, pr), `handoff`, `question <text>`, `blocked <reason>`, `result <raw>`, `deny <tool> <input>` (adds a `permission_denials` entry to the stdout envelope), `exit <rc>`, `hang`, `plant <file> <content>` (for the trust scenarios) |
| `chief-answer` | `answer <text>`, `escalate <reason>`, `reply <raw json>`, `hang` |
| `reviewer` | `review <verdict> <body>` |
| `librarian` | `lesson <file> <title> <text>`, `result <added> <merged> <stale>` |
| `miner`, `security` | `reply <file>` |
| `mechanic` | `repair <test file> <fix file> <status>` |

Every step that ends a run prints one stdout envelope. Its 26 keys are copied from the four real `claude -p --output-format json` results recorded on the owner's host (research.md R1). The chief-answer pass adds `structured_output`. So `record_denials` (D:381-389), `chief_envelope` (D:1099-1112) and the run log parse the same shape they get in production.

Commits made by the steps take their identity from the `GIT_AUTHOR_*` and `GIT_COMMITTER_*` variables the fixture exports (F:36). These reach the run through `eng_env` (F:267). An identity in the repo's git config would fail the gate's config check (D:215-228), so the steps never write one.

The engineer steps hide how a PR comes to exist. Before feat-56 4c, `pr` pushes the branch and runs `gh pr create` itself, as `eng.md` says today. From 4c the run has no `gh` login: when the run's environment carries `TEAM_OUT`, `pr` writes `branch.bundle`, `pr-body.md` and a `result.json` without a URL into it, and the host's push and `gh pr create` reach the same front fake. Scenarios do not change. Only the step does, in the 4c PR.

### D4. Clock: `TEAM_TODAY`, back-dated files and relative timestamps; no fake `date`
- Day-keyed outputs (librarian night, miner and security records, report names, the chief's daily-log section) follow `TEAM_TODAY` (`team_today`, L:615-628). The harness sets it per world. It is unset by the base fixture (F:37) and only the bot scenarios set it.
- Ages are file mtimes read with `find -mmin`: the engineer timeout (D:1419-1423) and lock staleness (L:470-472). `e2e_backdate <file>` runs `touch -t 200001010000`, the form `tests/team_dispatch_finalise_test.sh:229` already uses on both OSes.
- `team-status` ages and the seven-day chief count use `date +%s` against record fields (`bin/team-status:183`, :226-236). The harness writes those fields relative to now, as `tests/team_status_test.sh:64` does.
- Trust timing (ready label time, `lastEditedAt`, rename) is GitHub data in the fake, controlled by the builders (F:318-363).
- Rejected: a `date` shim on `PATH`. The engineer keeps `PATH` (L:1329-1330), so the shim would reach the run. `find -mmin` would ignore it, which splits the clock. And BSD and GNU `date` take different flags.
- Rejected: a `TEAM_NOW` override in `bin/`. That is a product change made for a test, and out of scope (Non-goals).
- Real waiting is limited to the existing short polls (`wait_for`, 0.1 s steps, F:386-393), the 3 s kill grace after a timeout (D:293-300), and one `chief_answer_seconds: 1` case (the minimum, L:76).

### D5. No network, checked rather than assumed
- `curl` and `wget` on the harness `PATH` are fakes that log and exit 97. `GIT_ALLOW_PROTOCOL=file` (F:3 sets `file:https:ssh`; the harness narrows it to `file`). `GH_TOKEN` and `GITHUB_TOKEN` are unset (F:37). The fake `claude` never execs a real one.
- `e2e_offline` runs at the end of every world. It fails when `calls.log` or any stderr capture holds `fake gh: unhandled`, when the `curl` log is non-empty, or when any `$FAKE/remotes` URL is not a local path.
- The notify hook (`$HOME/.claude/hooks/claude-notify.sh`, called by the librarian, miner, security auditor and mechanic) is a logging stub in the world's `HOME`, as each bot suite does today (`tests/team_librarian_test.sh:137`). The harness builds that path from parts (`e2e_hook_path`) so no suite file holds the literal `/claude/hooks`. After #125, a suite holding it is moved into the `test_isolation` shards (research.md, Concurrent PRs).

### D6. One world per scenario, many assertions per world
A world is `new_env` plus the e2e additions:
- a config repo with a bare remote `o/team-config`, so the librarian's preflight passes (`bin/team-librarian:227-234`);
- the agent cards in `$HOME/.claude/agents` (after #126, `new_env` does this);
- the notify stub.

Each scenario then asserts everything observable on that world. Scenarios are independent: a failure in one never cascades. Accessors `e2e_work_dir <key>` and `e2e_run_io <key>` are the only way a scenario reaches the worktree or the run directory. Today they return `$TEAM_STATE_DIR/worktrees/<key>` and `runs/<key>.io` (F:419-420). After feat-56 3.5 they return `runs/<key>/work` and `runs/<key>/in` or `out`, and only the accessor changes.

### D7. The other bots run for real in the same world
- **Librarian.** `e2e_merge_pr`, then `team-librarian` with `TEAM_TODAY` set the day after the merge. The librarian pass is scripted (`lesson`, `result`). The scenario checks the lesson file on the config remote's `main`, the single commit `librarian: +1 lessons, 0 merged, 0 flagged stale` and the night record.
- **Mechanic.** The failing bot is real: two dispatcher runs fail the same way in the world, for example two engineers that exit 0 with no result file. Then `team-mechanic repair --recent` picks that class (`bin/team-mechanic:595-616`). The engine checkout is a minimal repo with a bare origin, holding the files the script requires (`claude/agents/eng.md`, `scripts/changelog.sh`, `scripts/public-safety-check.sh`, `changelog.d/`). `TEAM_MECHANIC_SANDBOX` points at an exec wrapper and `TEAM_MECHANIC_TEST_COMMAND` at a stub suite, as `tests/team_mechanic_test.sh:35, 365-381` does, so the real suite never runs inside the e2e. If the builder stays under about 20 lines it lives in `e2e_fixture.sh`. Otherwise it is extracted from `team_mechanic_test.sh` into a shared fixture in the same PR, with that suite's check count unchanged.
- **Miner and security.** `--dry-run` against the same fake GitHub, with `TEAM_MINER_REPO` pointing at a scratch checkout. That checkout holds a stub `scripts/review-eval/review-eval` and the real `scripts/public-safety-check.sh`, as `tests/team_miner_test.sh:155-165` does. The scanners are absent, so the auditor reports `not installed` (`bin/team-security:351-388`). One full miner run with a scripted reply files a `correction,draft` issue. That is the only miner write the e2e asserts.
- **Chief.** Only the scripted surface is testable without a model (research.md D1): the SessionStart context hook (board, open questions, lessons, labels), the write and Bash guards, and the dispatcher skipping `epic`. Epic checklists and progress reports are prose in `claude/agents/chief.md:71-83`, and no script computes them. The e2e asserts the inputs the chief reads (`team-status --json --all`, the hook context), and the live smoke covers the model.
- **team-status and team-schedule.** `team-status` and `team-status --json --all` after each lifecycle world. `team-schedule print` renders units for the world's config dir. Nothing is installed or enabled.

### D8. Speed budget and how it is held
Measured on `main` (research.md R3): an idle tick costs about 0.27 s, a claim tick about 1.05 s and a finalise tick about 1.7 s. A full claim-to-PR cycle is about 2.8 s, with 25 `gh` calls. `new_env` is about 70 ms. macOS runs about 2.7 times the Linux CPU (fix-47 proposal). The CI runners are 4 vCPU on `ubuntu-latest` and 3 vCPU on `macos-latest` (research.md W1, W2).
- Budget: the seven `e2e_*` suites' seconds in `run-all.sh`'s table add up to 180 or less on `ubuntu-latest`, and no suite takes more than 45 s there. On `macos-latest` each suite stays under `TEST_TIMEOUT` (300 s), so 120 s or less at 2.7 times. From the R3 tick costs, the scenario plan in tasks.md is estimated at 140 to 180 Linux-seconds. That is close to the budget, so task 8.5 measures it, and any scenario that only repeats a unit case is cut if the sum passes 180.
- Rules that keep it there:
  - about 40 dispatcher ticks per suite at most;
  - one world per scenario;
  - the seed bare repo built once per suite (F:275-288);
  - no `sleep 300` engineer except in the timeout world, where back-dating the pid file ends it on the next tick;
  - one `chief_answer_seconds: 1` case;
  - no unit-matrix rows: a variation already covered by a `team_*` suite is not repeated.
- Wiring: `tests/run-all.sh` discovers `tests/e2e_*_test.sh` with no edit (its `*_test.sh` glob, `tests/run-all.sh:76-98`), and `ci.yml` needs no change (`tests/ci_discovery_test.sh` forbids naming suites in it). Each e2e suite gets a `SLOWEST_FIRST` line, placed after the `team_*` entries and away from the lines #125 edits. The harness itself is `tests/e2e_fixture.sh`, which does not end in `_test.sh`, so it is never run as a suite. `./tests/run-all.sh --only 'e2e_*'` runs just the e2e suites.
- Portability: bash 3.2 and BSD tools (`tests/portability_test.sh` scans every tracked file under `tests/`). No `mapfile`, `declare -A`, `${x,,}`, `date -d`, `timeout` or `grep -P`. Each PR's proof shows the Linux and macOS seconds from CI.

### D9. Fits after #125 and #126, and survives feat-56
- Order: task group 1 starts after both PRs merge (Impact). #125 removes `fk`/`jarr`, makes `pk` set `PK`, and turns `nclaude`/`claude_file` into globs keyed by agent name (research.md, Concurrent PRs). The front `gh` never calls fixture internals, and role names stay glob-safe. #126 installs the agent cards in `new_env`, records `--settings`, `--agents` and stdin, and moves the reviewer to stdin. The `claude` wrapper keeps those recordings.
- Names: suites are `tests/e2e_*_test.sh`. They avoid the reserved prefixes `escape_*` (feat-56 D8), `isolation*` and `test_isolation*` (#125) and `runner_node*` (feat-56 5c.4). The trust scenarios therefore live in `e2e_trust_test.sh`, not `escape_*`.
- The escape registry (`tests/escape_registry_test.sh`, #126) scans `bin/` only, so test code may call the fake `claude` freely. The e2e adds no `claude -p` call site to `bin/`.
- feat-56 seams, each changed in the group's own PR:
  - 3.5: `e2e_work_dir` and `e2e_run_io` (D6);
  - 4a: the engineer steps write into `$TEAM_OUT`;
  - 4c: the `pr` step stops pushing (D3);
  - 5d: the runner passthrough.

  At 5d `runner` defaults to `auto` and `runner: off` blocks engineer runs, so the harness gets a fake `bwrap` and `systemd-run` that exec their payload, recorded and argv-checked. This is the same pattern as the fixture's fake `bwrap` (F:42-43) and `team_checks_fixture.sh`'s `bwrap.on`. Scenarios assert outcomes, so they do not change.

### D10. Trust-boundary scenarios and placeholders
- On `main` once #126 lands (asserted end to end in a full lifecycle world):
  - The engineer plants `.claude/settings.local.json` with a `Stop` hook and a `.mcp.json` command in its worktree. The reviewer, chief-answer, librarian and miner passes all run with `--setting-sources ""`, and no canary file appears. The wrapper fires the planted hook only when `--setting-sources` is not `""`, as `escape_host_pass_test.sh` does (escape case 18, reviewer half).
  - The reviewer's stdin holds the fenced diff with the engineer's edited line. Its cwd is an empty scratch directory and not the worktree, and its argv has `--tools ""` and no `--add-dir`.
- On `main` today:
  - The engineer moves `origin/HEAD` in the shared clone, adds a `refs/replace` object and edits `CLAUDE.md` in its worktree, then asks a question. The chief-answer stdin holds GitHub's `CLAUDE.md` (escape cases 6 and 7; `L:2374-2410`).
  - A handoff run writes `core.fsmonitor` into its worktree's git config. The resume refuses with `git config of <dir> holds entries the dispatcher does not accept`, and the planted command's canary never runs (D:251-270). Group 3's escape cases 1 to 4 replace this with the own-clone version.
  - An issue body holding the fence ends `failed` `fence collision`, and the issue text never reaches a `claude` argv or prompt (`D:1743-1766`).
- Placeholders: `e2e_pending <group> <cases> <marker>` prints `skip: feat-56 <group> not landed (escape case <n>)` while the group's marker is absent from `bin/`. It fails with `feat-56 <group> has landed: replace the placeholder for escape case <n>` once the marker is present, so a placeholder cannot outlive its group. This is the same stale-exemption rule `escape_registry_test.sh` applies. The markers are:

| Group | Marker in `bin/` | Escape cases |
|---|---|---|
| 3 | `team_git_seed` called in `team-dispatch` | 1, 2, 3, 4, 5, 8 |
| 4a | `TEAM_OUT` in `team-dispatch` | 9, 11 |
| 4b | `team_handback_accept` defined | 10, 21, 22 |
| 4c | `gh pr create` in `team-dispatch` | 11, 26 |
| 4d | `team-proof/` in `team-dispatch` | 25 |
| 5a | `bin/team-run-isolated` exists | 18 (resume half) |
| 5b | `runner_limits` in `team-lib.sh` | 13, 14, 16, 19, 23 (`skip (no bwrap)` stays a skip, never `ok`) |
| 5d | `runner` default `auto` in `team-lib.sh` | 15, 24 |
| 6 | `blockReadsOutsideWorkingDirectories` in `team-librarian`'s own settings writer | librarian Write outside its copy |
| 8 | `## Threat model` rule in `openspec/config.yaml` | 17 |

  Escape case 12 (hidden bare repo) has no group task. It stays a unit case in `tests/team_lib_test.sh:1101`.

### D11. Live smoke, owner only
`tests/live/factory_smoke.sh` is never discovered: it is in a subdirectory and has no `_test.sh` suffix. It refuses to start unless `DNW_LIVE_SMOKE=1` is set. Command:

```bash
DNW_LIVE_SMOKE=1 ./tests/live/factory_smoke.sh --owner <your-github-login> [--keep] [--budget-usd 3] [--question]
```

1. **Preflight.**
   - `claude` answers `--version`.
   - `gh auth status` succeeds with `GH_TOKEN` unset, and the token's scopes include `delete_repo` (otherwise it prints `gh auth refresh -s delete_repo` and exits 2).
   - The checkout's `bin/` scripts are used, never the installed copies.
2. **Throwaway repo.**
   - Create `gh repo create <owner>/dnw-smoke-<UTC yyyymmddHHMM>-<4 hex> --public --add-readme`. It is public because rulesets and branch protection on a private repo need a paid plan (research.md W7).
   - Tag it with `gh repo edit --add-topic dnw-smoke`.
   - Poll until `main` exists (research.md W9).
   - Push `.claude/team.json` declaring one check (`bash scripts/check.sh`) and the script itself.
   - Then `POST repos/<o>/<r>/rulesets` with `deletion`, `non_fast_forward` and `pull_request` (0 approvals), and confirm with `GET rules/branches/main`. A direct push must now be rejected. The order matters because the ruleset blocks the seed push.
3. **Scratch team.**
   - A scratch `TEAM_CONFIG_DIR`: a git repo with a local bare origin, holding `config.json` (owners, the one repo, `label_actors` = the owner, `chief_answers` = whether `--question` was given), a three-line `chief.md` and `lessons/`.
   - A scratch `TEAM_STATE_DIR`.
   - A `claude` shim first on `PATH` that adds `--max-budget-usd <n>` before `--` and execs the real `claude`. It is the only argv change, and only the smoke has it.
4. **Lifecycle.**
   - File issue 1 ("Append the line `smoke ok` to README.md"), label it `ready`, and run `team-dispatch --once <o>/<r>#1` every 20 s for up to 25 minutes.
   - Assert:
     - the record is `pr` with `checks.status` `passed`;
     - the PR is open, `Closes #1`, has `## Lessons`, and its head adds `smoke ok`;
     - a `## team reviewer` comment exists (the repo has no CI review);
     - `team-status` shows `checks=passed`.
   - With `--question`, issue 2 asks the engineer to choose between two equally valid wordings, and the scenario asserts a `## team answer (chief)` or `## team question` comment and a resumed run.
5. **Lessons.** `gh pr merge --squash`, wait for the issue to close, run `team-librarian --date <merge day UTC>`, and assert a new file under the scratch config repo's `lessons/`. This also settles whether `--merged-at` is read in UTC (research.md U5).
6. **Clean up.** `team-dispatch --gc`. A trap deletes the repo with `gh repo delete <o>/<name> --yes`, but only when the name has the `dnw-smoke-` prefix and the repo carries the `dnw-smoke` topic. It then removes the scratch dirs. `--keep` skips the delete and prints the URL.
7. **Report.** One line per step, `PASS` or `FAIL`, then the PR and issue URLs and the summed `total_cost_usd` from the run logs. Real engineer runs on this host cost $0.36 to $0.98 each (research.md R1).

The smoke runs the engineer with the owner's credentials until feat-56 5d, on a repo that holds nothing. Issue and PR text is public, so nothing private goes into it.

## Patterns to mirror
- Suite layout: `#!/bin/bash`, `set -euo pipefail`, source the fixture, `echo "-- <area>"`, then worlds of `new_env`, builders, `tick`, `wait_run`, `tick`, `check "<name>" <predicate>`, and finally `echo "$pass passed, $fail failed"`. The suite exits non-zero on any FAIL (`tests/team_dispatch_finalise_test.sh:1-21, 253-255`).
- Check names describe the world and the outcome: `"pr with Lessons: issue keeps claimed:eng"` (`tests/team_dispatch_finalise_test.sh:19`).
- Probes: `labels_of`, `rec`, `comments`, `ncalls`, `claude_file <agent> <ext>`, `never_ready` (F:373-436).
- Wrapping a fake: `mv` it to `<name>.base` and exec the base after the side effect (`tests/escape_host_pass_test.sh`, #126).
- Canary files for planted code (`tests/team_lib_test.sh:916-1100`).
- Skips print `skip: <reason>` and never count as `ok` (`tests/team_gate_bwrap_test.sh:7`).
- Bash 3.2 habits: `${a[@]+"${a[@]}"}` for empty arrays, `tr` for case, `touch -t` for ages (research.md, Fixtures).

## Test approach
- Fail first, in two layers:
  - **Harness.** `tests/e2e_harness_test.sh` is written first and fails until the harness exists. It checks that `pr create` from a pushed branch writes the PR file with the bare ref's sha, that an unknown verb reaches the base fake's exit 99, that `e2e_offline` fails on a planted `curl` call, and that the step queue pops in order and falls through to `claude.base`.
  - **Scenarios.** Each scenario tests behaviour that already exists, so its fail-first proof is a control: the builder runs it once against a mutated `$T/bin/team-dispatch`. The fixture copies `team-dispatch` and `team-lib.sh` into each world (F:298), and the harness copies the other `bin/team-*` scripts the same way, so a `sed` on the copy breaks the asserted line. The PR's Proof shows the failing check names, then the pass on real code. The mutation is never committed.
- Every scenario annotation in the spec names the mined source line and the unit test that covers the piece. tasks.md maps each scenario to its suite.
