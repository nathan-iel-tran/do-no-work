## Why
`allow_repos` makes the owner list every repo the team may touch, and every new repo is a config edit in a private repo. The owner wants to opt a repo in or out from GitHub itself. A GitHub topic does that: `gh repo edit <owner>/<repo> --add-topic claude-team` enrols a repo, removing the topic drops it, and only repo admins can set topics, which is the trust basis.

## What Changes
- **Config** (`bin/team-lib.sh`, `examples/team/config.json`): new optional string `allow_topic` (a GitHub topic, for example `claude-team`). Unset keeps today's behaviour. When set, a repo is in scope only when `allow_repos` allows it, it carries that topic and it is not archived, and no deny rule matches. `allow_repos` may then be just `owner/*` for every owner.
- **One scope function** (`bin/team-lib.sh`): per owner in `owners`, one `gh search repos --owner <o> --topic <t> --json fullName,isArchived --limit 1000` per process, cached in the caller's scratch directory. `team_repo_allowed` applies it after the existing allow and deny checks, so `team-dispatch`, `team-librarian` and the chief hook, which already gate on `team_repo_allowed`, share one scope with no per-script copy. `team_scope_repos` lists the in-scope repos.
- **Fail closed**: a failed search (API error, timeout, malformed answer or the 1000-result cap) puts no repo of that owner in scope, logs the reason and makes `team_repo_allowed` exit 2 for that owner's repos. The dispatcher tick exits 1, the librarian fails the night and the chief hook reports the scope unavailable. Nothing falls back to "all repos", and nothing retries inside the process.
- **Archived repos** are never in scope.
- **Status** (`bin/team-status`): when `allow_topic` is set, a `scope` section lists the resolved in-scope repos (text mode; `--json` keeps its shape). It calls `gh` read-only and never `claude`.
- **Chief hook**: the config section names the topic and lists the in-scope repos; the board keeps only in-scope repos.
- **Docs**: `docs/team.md` explains how to opt a repo in and out and why topics are the trust basis; `docs/config.md`, `docs/scripts.md` and `docs/hooks.md` follow.

## Non-goals
- No per-repo topic lookup and no webhook: scope is resolved once per process from the owner-level search.
- No change to who may apply `ready`, to `label_actors`, to the engineer's tools or deny list, or to any other part of the dispatch, run or review flow.
- `--json` output of `team-status` is not extended.
- Topic matching is exact, one topic only. No topic wildcards, no list of topics.
- No retry or stale-cache fallback when the search fails.

## Impact
- Modified spec `software-team`: Private team config (the `allow_topic` key), Repo allow and permanent deny (the topic condition), Zero-token status (the scope section may call `gh`). Added: Topic scope. The Zero-token status text includes the `question` wording from `feat-37-team-question`, so archive `feat-37-team-question` before this change.
- Guard files: `bin/team-dispatch` and `bin/team-lib.sh` are in the `dnw-apply` alert list, so the owner is told once. No guard hook (`autonomy-gate`, `autonomy-toggle`, `gate-self-merge`, `openspec-autonomy`) and no deny rule changes.
- What an agent could do afterwards that it could not before: nothing new when `allow_topic` is unset. When it is set, the topic can only narrow `allow_repos`, never widen it, so enrolling a repo needs both an `allow_repos` entry and a topic set by a repo admin. An admin of any repo under an allowed owner can therefore enrol that repo, but a `ready` label from someone in `label_actors` is still required before anything runs. Removing a topic takes effect when GitHub's search index catches up; `deny_repos` is the immediate stop.
- Already-installed machines: `dnw-apply` installs the files. The owner edits the private `config.json` to adopt `allow_topic`; nothing else.
- Installers: only `bin/` and `claude/hooks/` files change, all in the managed set, so neither installer changes.
- Files: `bin/team-lib.sh`, `bin/team-dispatch`, `bin/team-librarian`, `bin/team-status`, `claude/hooks/team-chief-context.sh`, `examples/team/{config.json,chief.md}`, `tests/team_{lib,scope,status,hooks,dispatch,librarian}_test.sh`, `docs/{team,config,scripts,hooks}.md`, `changelog.d/feat-39.md`.
