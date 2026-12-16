## Approach
Scope stays a single question, "may the team touch `owner/repo`?", answered by `team_repo_allowed` in `bin/team-lib.sh`. The topic becomes one more condition inside that function, so the dispatcher, the librarian and the chief hook cannot drift: they already call it and they gain no scope code. The only new caller work is giving the lib a scratch directory to cache in.

## Config
`allow_topic`: optional string, default `""` meaning unset. Validated with `^[a-z0-9][a-z0-9-]{0,49}$` (GitHub's topic format) against the file as written, so an explicit `""` is an error rather than a silent "no scoping"; the `""` default is added after validation. `allow_repos` is unchanged and may be `["owner/*"]` per owner. `owners` also bounds the topic search: a repo of an owner not in `owners` is never in the topic set.

## Library
| Function | Does |
|---|---|
| `team_scope_init <dir> [gh-timeout-seconds]` | Sets `TEAM_SCOPE_DIR=<dir>/scope`, recreating it empty. Call once per process after `team_config_load`. The timeout (0 or absent: none) bounds each search; the chief hook passes 4 |
| `team_scope_resolve` | No-op returning 0 when `allow_topic` is unset. Otherwise searches each owner once and caches. Returns 0 when every owner resolved, 1 when any failed, 2 when the cache dir is missing or config is not loaded |
| `team_scope_repos` | Prints the in-scope repos (topic set filtered through `team_repo_allowed`'s allow and deny rules), sorted, one per line. Returns what `team_scope_resolve` returned; repos of failed owners are absent |
| `team_scope_failed` | Prints the owners whose search failed, one per line |
| `team_gh_timed <seconds> <out> <gh args>` | Runs `gh` with stdout to `<out>`, stderr to `<out>.err`, killed after `<seconds>` (0: no limit; returns 143 on timeout). Moved from the chief hook, which now calls it |
| `team_repo_allowed` | Existing allow, deny, engine and config-repo check first; then, when `allow_topic` is set, the topic set. Returns 0 in scope, 1 not allowed or not in the topic set, 2 when the scope cannot be decided (cache not initialised, or the repo's owner failed to resolve) |

Cache files under `$TEAM_SCOPE_DIR`: `repos.txt` (topic repos of the owners that resolved, one `owner/repo` per line, as GitHub spells them), `failed.txt` (owners whose search failed, lowercase), `done` (the `team_scope_resolve` return code, written last). File state, not shell variables, so `$(team_repo_allowed ...)` and subshells share it. A second call in the process reads the cache and does not log again, so a failed owner is reported once and never retried.

One search per owner, never per repo:

```
gh search repos --owner <owner> --topic <allow_topic> --json fullName,isArchived --limit 1000
```

The answer must be a JSON array whose elements have a string `fullName` and a boolean `isArchived`, with fewer than 1000 elements (1000 means the result may be cut off). Anything else is a failed search for that owner. Archived repos are dropped when the cache is written. Matching is case-insensitive (`awk` `tolower`, bash 3.2 and BSD safe).

Failures are logged once to stderr as `team: scope: <owner>: <reason>`, with the gh error clipped to one line. `team_repo_allowed` for a failed owner's repo writes `team: scope: <repo>: topic scope unavailable for <owner>` and returns 2, which every caller already treats as "cannot decide": the dispatcher logs an error (tick exit 1), the librarian `fail`s, the hook shows `board unavailable`.

## Callers
- `team-dispatch`: `team_scope_init "$SCRATCH"` after the scratch dir exists. `schedule` calls `team_scope_resolve` before the resume and new passes and `err`s on failure, so every tick with a broken search exits 1 even when the board is empty. `repo_gate` is unchanged; it already runs before the per-issue events and GraphQL calls, so out-of-scope repos cost no further API calls. A handed-off run of a repo that lost the topic is skipped like a denied repo and stays `handoff`. `--gc` is untouched: cleanup of finished worktrees does not depend on scope.
- `team-librarian`: `team_scope_init "$SCRATCH"` after the scratch dir exists; `collect_lessons` starts with `team_scope_resolve || fail ...`. The PR search stays one `gh search prs` per owner; `allowed_repo` drops PRs of out-of-scope repos as before.
- `team-chief-context.sh`: `team_scope_init "$SCRATCH" "$GH_TIMEOUT"` after the config loads; the config section prints `scope topic: <topic>` and `in scope now: <repos>` (first 40, `... N more`), or `in scope now: unavailable (<reason>)`. `board_allowed_repos` keeps its filter and puts the first stderr line of a failed check in `BOARD_ERROR`. `gh_timed` moves to the lib.
- `team-status`: after the librarian line, in text mode only, when `$TEAM_CONFIG_DIR/config.json` exists: `team_config_load` (a config error is reported and exits 1), then, if `allow_topic` is set, `team_scope_init` on a scratch dir and `team_scope_repos`. Output: `scope  topic <t>  <n> in scope`, then one indented repo per line; with failures, `scope  topic <t>  <n> in scope, search failed for: <owners>` and exit 1. No config, `--json` or an unset topic print nothing and call no `gh`.

## Security
- The topic can only narrow `allow_repos`. A repo needs an `allow_repos` match, no deny match and the topic. Deny, `engine_repo` and the private config repo are checked first and win.
- Trust basis: only repo admins can add a topic. `ready` still has to be applied by a `label_actors` login, so enrolling a repo grants nothing by itself.
- A topic search is eventually consistent. A removed topic drops the repo when the index catches up; `deny_repos` stops it at once. The doc says so.
- The search runs as the host's `gh` login, so a repo that login cannot see is out of scope (fail closed).
- `gh search repos` leaves out forks by default, so a fork with the topic is out of scope.

## Tests
Written first, in `tests/team_lib_test.sh` (config rules, `team_repo_allowed` matrix, cache, one search per owner, fail-closed cases, `team_gh_timed`), `tests/team_scope_test.sh` (one fake `gh`, one world: dispatcher dry-run, librarian dry-run, chief hook and `team-status` over the same repos, plus the failing-owner tick), and, for the real ticks and nights, `team_{dispatch,librarian,hooks}_test.sh` (a failed owner, a removed topic that blocks a handoff resume, the hook's 4 second bound on the scope search). `team-status` is covered in `team_scope_test.sh`; its existing suite keeps proving that no config and no topic means no `gh` call. The `gh` fakes serve `search repos` (and `search issues`, `search prs`) from files. No test touches the network or the real home.
