## Why
feat-170. The software team (the chief, `team-dispatch`, the `eng` and `designer` engineers, the reviewer pass, the librarian, miner, mechanic, security auditor, `team-status` and `team-schedule`) has 85 suites under `tests/`, and nearly all of them test one piece. No test drives an issue all the way from `ready` to a filed lesson.

- The seams are where it breaks. The fake engineer in `tests/team_dispatch_fixture.sh:212-216` only makes an empty local commit and writes a PR URL; the PR record is pre-seeded by `add_pr`. Nothing pushes a branch, opens a PR, merges it, or hands the merged PR to the librarian. The dispatcher, the librarian and `team-status` are each tested against hand-written state the others are supposed to produce.
- Every bot suite has its own fake `gh` and `claude`: `team_chief_answer_test`, `team_roles_test`, `team_miner_test`, `team_security_test`, `team_mechanic_test` and `team_librarian_test` each carry a private fork (research.md, Fixtures). A behaviour that only shows when two bots meet, such as dispatcher failures feeding the mechanic or merged PRs feeding the librarian, has no test.
- feat-56 is about to rewire the run path: own clone per run, `/in` and `/out`, a bundle the host pushes, the bwrap runner (`openspec/changes/feat-56-trust-boundary/tasks.md` groups 3 to 8). Each group swaps internals that today's unit tests assert on directly. A suite that asserts only what GitHub and the owner see (labels, comments, PRs, run records, `team-status`) proves the loop still works after each group lands.
- Real runs show the gaps are not hypothetical. On the owner's host the nightly librarian failed five nights running with `config dir ... is not the root of its git repo`, and all four recorded engineer results carried `permission_denials` (research.md, Real runs).

## What Changes
- **One e2e harness**, `tests/e2e_fixture.sh`. It sources `tests/team_dispatch_fixture.sh` and does not fork it. It adds:
  - a front `gh` that handles what the base fake lacks (`pr create` from a branch pushed to the local bare remote, `pr diff` from that remote, `search prs` for merged PRs, `issue create`, `repo list`, `repo view --json visibility`, `--jq`) and passes every other call through to the base fake;
  - a scriptable fake `claude`, one step queue per role, that wraps the base fake. The queues live under `$FAKE/e2e/`, the one place an engineer started with `env -i` can still reach;
  - holds that stop a `gh` call or a model step at a named point until the test releases it, so concurrency and crash scenarios do not race;
  - a config repo and an engine repo as local bare remotes;
  - `TEAM_TODAY` and `touch -t` back-dating instead of a fake `date`;
  - a no-network guard.
- **Seven e2e suites**: the harness self-test `tests/e2e_harness_test.sh`, then `e2e_lifecycle_test.sh`, `e2e_question_test.sh`, `e2e_failure_test.sh`, `e2e_recovery_test.sh`, `e2e_bots_test.sh` and `e2e_trust_test.sh`. They are found by `tests/run-all.sh`'s `*_test.sh` glob with no CI change. Each scenario builds one world and asserts many outcomes on it. Budget: the suites' seconds in the run-all table add up to 180 or less on `ubuntu-latest`, and each suite runs under `TEST_TIMEOUT` on `macos-latest`.
- **Scenarios** (spec delta): the lifecycle from `ready` to a lesson on the config repo; question, chief answer, escalation, owner answer and handoff resume; engineer failure, timeout, bad `result.json` and denied commands; concurrent ticks and the lock; a crash mid-run then an idempotent re-tick; the librarian refusing a config dir that is not its repo root (the failure seen on the owner's host); two gaps pinned as they behave today, so their fixes must flip the checks: a claim stuck with no record, and an engineer left running after its wrapper dies; the chief's scripted surface for epics; mechanic repair of a failing bot; miner and security dry runs; and `team-status` output.
- **Trust-boundary e2e** for what is on `main` today. Host passes run with no setting sources: the offline suite asserts this in argv, and the live smoke proves a planted hook never fires against the real `claude`. The reviewer reads the diff on stdin. GitHub's `CLAUDE.md` reaches the chief-answer pass despite a poisoned clone (escape cases 6 and 7). Planted git config is refused. Each later feat-56 group gets a placeholder that prints `skip` until the group lands and fails once it has, so it cannot be forgotten.
- **An opt-in live smoke**, `tests/live/factory_smoke.sh`. The owner runs it by hand, never CI. It uses real `claude -p` and a throwaway public GitHub repo, which it deletes afterwards.

## Non-goals
- No change to the behaviour of any `bin/team-*` script, hook, agent card or installer. The suite tests today's behaviour. Where a scenario exposed a gap, it is listed in research.md (Findings) as a follow-up, not fixed here.
- No change to the guard hooks (`autonomy-gate`, `autonomy-toggle`, `gate-self-merge`, `openspec-autonomy`) or to the deny rules in `claude/settings.example.json`.
- No fake `date`, no `faketime`, no network, no real `claude` or GitHub in CI.
- No replacement of the unit suites. Each existing `team_*_test.sh` keeps its cases. The e2e suites add cross-piece scenarios only.
- No model-quality testing. The chief's interactive judgement, the engineer's code and the reviewer's verdict text are model behaviour, and the fakes script them. Only the live smoke touches a real model.
- No archive of this change, and no edit to `openspec/specs/` outside it.

## Impact
- Code: new `tests/e2e_fixture.sh`, seven `tests/e2e_*_test.sh` suites, `tests/live/factory_smoke.sh`, and a `SLOWEST_FIRST` entry per suite in `tests/run-all.sh`. If the mechanic world needs it, `tests/team_mechanic_test.sh`'s engine-repo builder is extracted to a shared fixture (design D7). No `bin/` file changes.
- Specs: a new capability `factory-e2e` (ADDED requirements only), so it cannot conflict with the `software-team` or `pr-tooling` deltas of open changes (feat-56, fix-47).
- Docs: `docs/operations.md` (how to run the e2e suites and the live smoke) and `docs/team.md` (a pointer under Files). `tests/live/factory_smoke.sh` is a test helper, not an installed CLI script, so `docs/REFERENCE.md` and both installers are untouched.
- Guard hooks and deny rules: not touched. An unattended agent can do nothing afterwards that it could not do before. The suite only reads the hooks' and the dispatcher's behaviour.
- Installed machines: nothing beyond `dnw-apply`, and not even that, since no installed file changes. The live smoke needs the owner's `gh` login with the `delete_repo` scope (`gh auth refresh -s delete_repo`, once, by hand) and a working `claude` login.
- Concurrent work: PR #126 (feat-56 group 2: host-pass flags, reviewer on stdin, `escape_registry_test.sh`) is merged, and this change is mined against it. Task group 1 waits only for PR #125 (fix-47: fewer spawns in the fixture, `isolation-suites.sh`). The 500-line size check from #129 applies to each implementation PR (design D9).
- CI time: the suites add an estimated 140 to 180 suite-seconds on Linux and about 2.7 times that on macOS, spread across `run-all.sh`'s parallel jobs (design D8).
