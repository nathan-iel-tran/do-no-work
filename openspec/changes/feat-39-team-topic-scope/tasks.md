## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no `timeout`, `flock`, `mapfile` or GNU-only flags. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with fake `gh` and `claude` on `PATH`; never the real home, never the network.
- Public repo: placeholders only (`o/app`, `alice`), nothing personal.
- `tests/run-all.sh` belongs to `feat-38-parallel-ci-tests`: do not edit it. A new `tests/*_test.sh` is discovered without a change to it.
- Archive after `feat-37-team-question`: the Zero-token status text here carries its question wording.

## 1. Config key
Files: `tests/team_lib_test.sh`, `bin/team-lib.sh`, `examples/team/config.json`.
- [x] 1.1 Tests: `allow_topic` defaults to empty; `claude-team` and `a` accepted; number, empty string, uppercase, space, comma, leading hyphen and 51 characters rejected with `team: config: allow_topic`
- [x] 1.2 Implement the default and the check; add `allow_topic` to `examples/team/config.json`

## 2. Scope resolution in the library
Files: `tests/team_lib_test.sh`, `bin/team-lib.sh`.
- [x] 2.1 Tests, `team_repo_allowed` with a fake `gh`: topic present and absent, deny beats topic, engine repo and config repo beat topic, archived excluded, case-insensitive, owner outside the search, unset key never calls `gh`, denied repo triggers no search
- [x] 2.2 Tests, fail closed: non-zero exit, malformed JSON, missing fields, 1000 results and a timeout each give exit 2 for that owner's repos, one stderr line naming the owner, no retry in the process, the other owner unaffected; `team_scope_failed` names the owner
- [x] 2.3 Tests, cache: one search per owner for many calls, also through `$(...)`; `team_scope_init` resets; call without `team_scope_init` exits 2 when the key is set; `team_scope_repos` lists the allowed topic repos sorted
- [x] 2.4 Tests: `team_gh_timed` returns the gh exit code, 143 on timeout, writes stdout and stderr files
- [x] 2.5 Implement `team_scope_init`, `team_scope_resolve`, `team_scope_repos`, `team_scope_failed`, `team_gh_timed` and the topic step in `team_repo_allowed`

## 3. Callers
Files: `tests/team_scope_test.sh`, `tests/team_{dispatch,librarian,hooks}_test.sh`, `bin/team-dispatch`, `bin/team-librarian`, `claude/hooks/team-chief-context.sh`.
- [x] 3.1 Tests, consistency: one fake `gh` and one world; `team-dispatch --dry-run`, `team-librarian --dry-run` and the chief hook all keep `o/app` (topic) and drop `o/other` (no topic), `o/old` (archived), `o/secrets` (denied) and `o/engine`
- [x] 3.2 Tests, failing owner: the dispatcher exits 1 and starts nothing for that owner while the other owner's issue is still claimed; the librarian exits 1 before any PR search or agent run; the hook says `board unavailable` and names the failed owner, exits 0
- [x] 3.3 Tests: key unset leaves every caller's `gh` calls exactly as before (no `search repos`); a removed topic skips a handoff resume
- [x] 3.4 Tests, hook: config section names the topic and lists in-scope repos (clipped to 40); the 4 second gh bound still holds for board and scope searches
- [x] 3.5 Implement the three call sites and move `gh_timed` into the lib

## 4. Status
Files: `tests/team_scope_test.sh`, `bin/team-status`.
- [x] 4.1 Tests: scope section lists the in-scope repos and names the topic; one failed owner is named, exit 1 and stderr has the reason; `--json` unchanged and `gh` not called; no config and unset topic print no scope and call no `gh`; `claude` never invoked; invalid config exits 1 with the config error
- [x] 4.2 Implement `print_scope`

## 5. Docs, release notes and checks
Files: `docs/team.md`, `docs/config.md`, `docs/scripts.md`, `docs/hooks.md`, `examples/team/chief.md`, `changelog.d/feat-39.md`, `TODO.md`, `PLAN.md`, this `tasks.md`.
- [x] 5.1 `docs/team.md`: opt a repo in and out with `gh repo edit`, the trust basis (only admins set topics), search lag, the repo-scope security bullet; `docs/config.md` `allow_topic` row; `docs/scripts.md` cards for `team-status`, `team-dispatch`, `team-librarian` and `team-lib.sh`; `docs/hooks.md` card
- [x] 5.2 `changelog.d/feat-39.md` (one line), `TODO.md` and `PLAN.md` current
- [x] 5.3 `./tests/run-all.sh`, shellcheck on the changed scripts, `./scripts/public-safety-check.sh`, `./scripts/changelog.sh check`, the fleet comment check, `openspec validate feat-39-team-topic-scope --strict`, `openspec validate --all --strict`
