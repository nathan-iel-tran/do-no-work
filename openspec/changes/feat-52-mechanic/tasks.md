## 1. Spec
- [x] 1.1 Proposal, design and spec delta, `openspec validate feat-52-mechanic --strict`

## 2. Registry validator and guards (tests first)
- [x] 2.1 Check the drafted `roles` entry with feat-50's role checks (no second validator), tested end to end
- [x] 2.2 `team_mechanic_write_ok` (build and repair modes), `team_mechanic_bash_ok` and `claude/hooks/team-mechanic-write-guard.sh` with tests
- [x] 2.3 Chief Bash guard allows exactly `team-mechanic build --detach '<text>'` and `team-mechanic repair --detach [--recent|<key>]`, with tests

## 3. Command and agent
- [x] 3.1 `claude/agents/mechanic.md` and the agents test
- [x] 3.2 `bin/team-mechanic build` with fake `claude` and `gh` tests (refusal, write scope, invalid registry entry, owner-only PR)
- [x] 3.3 `bin/team-mechanic repair` tests (class of two, fenced untrusted logs, outside cause DM, failing test first, scope denials)
- [x] 3.4 Chief rule in `claude/agents/chief.md`
- [x] 3.5 Run directory outside `.claude/`, model-written tests run only in a sandbox (real-sandbox escape test), mechanic cannot run tests itself

- [x] 3.6 Review fixes: read-only gitfile and host-git state check, `needs-human` applied by the script, `--detach` with lock and stale-state message, bounded model run, no MCP or extra tools in a drafted role

- [x] 3.7 Security review fixes: `/run` hidden in bubblewrap, macOS `(deny default)` profile with realpath writes, `agent == role` and strict agent frontmatter, public-safety in its own job running the base script, protected files sent to `outside`, macOS temp-dir regression tests

- [x] 3.8 Re-review fixes: no tty ioctl/write and a new session with null stdin in the macOS sandbox, exact `name: <role>` in drafted agents, `public-safety` in the `BOOTSTRAP_CHECKS` examples

## 4. Docs and release
- [x] 4.1 README, `docs/team.md`, `docs/scripts.md`, `docs/hooks.md`, `docs/skills.md`, `docs/REFERENCE.md`
- [x] 4.2 `changelog.d/feat-52.md`, TODO, PLAN current state
- [x] 4.3 Full suite and shellcheck; `openspec validate feat-52-mechanic --strict`
