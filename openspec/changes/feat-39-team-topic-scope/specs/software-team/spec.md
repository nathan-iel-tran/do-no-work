## MODIFIED Requirements

### Requirement: Private team config
The team scripts and hooks SHALL read their settings only from `config.json` in `$TEAM_CONFIG_DIR` (default `${XDG_CONFIG_HOME:-$HOME/.config}/do-no-work/team`), validated by `team_config_load` in `bin/team-lib.sh`. `owners`, `allow_repos` and `label_actors` SHALL be non-empty string arrays and `engine_repo` SHALL be an `owner/repo`; the optional `allow_topic` SHALL be a GitHub topic (lowercase letters, digits and hyphens, starting with a letter or digit, at most 50 characters) and an explicit empty string SHALL be rejected; unknown keys, wrong types and unparseable JSON SHALL exit 2 with `team: config: <reason>`. Missing optional keys SHALL take the defaults in the design. The repo SHALL ship `examples/team/` (`config.json`, `chief.md`, `lessons/`) holding placeholder values only.

#### Scenario: Valid config with defaults
- **WHEN** `config.json` holds only `owners`, `allow_repos`, `label_actors` and `engine_repo`
- **THEN** `team_cfg .concurrency` prints `1`, `team_cfg .scheduler` prints `auto`, `team_cfg .handoff_ratio` prints `0.6` and `team_cfg .allow_topic` prints an empty line

#### Scenario: Unknown key
- **WHEN** `config.json` holds a key the design does not define
- **THEN** every team command exits 2 naming the key, and nothing is dispatched

#### Scenario: Missing config
- **WHEN** `$TEAM_CONFIG_DIR/config.json` does not exist
- **THEN** `team-dispatch` exits 2 with a message pointing at `examples/team/`

#### Scenario: Topic key accepted
- **WHEN** `config.json` sets `allow_topic` to `claude-team`
- **THEN** `team_config_load` succeeds and `team_cfg .allow_topic` prints `claude-team`

#### Scenario: Topic key rejected
- **WHEN** `allow_topic` is a number, an empty string, has an uppercase letter, a space, a comma or more than 50 characters
- **THEN** every team command exits 2 with `team: config: allow_topic` and the reason

### Requirement: Repo allow and permanent deny
`team_repo_allowed` SHALL return success only for a repo matched (case-insensitively, `owner/repo` or `owner/*`) by `allow_repos` and matched by none of: `engine_repo`, any `deny_repos` entry, and the GitHub `owner/repo` of `$TEAM_CONFIG_DIR`'s own `origin` remote. No `allow_repos` entry SHALL override these denials. When `allow_topic` is set it SHALL additionally return success only for a repo in the topic scope defined by the Topic scope requirement, and SHALL check the allow and deny rules first, so a denied repo is refused without a topic search.

#### Scenario: Engine repo under an allowed owner glob
- **WHEN** `allow_repos` is `["o/*"]` and `engine_repo` is `o/engine`
- **THEN** `team_repo_allowed o/engine` fails and `team_repo_allowed o/app` succeeds

#### Scenario: Private config repo is never a target
- **WHEN** `$TEAM_CONFIG_DIR` is a git repo whose origin is `https://github.com/o/team-config`
- **THEN** `team_repo_allowed o/team-config` fails even though `o/*` is allowed

#### Scenario: Topic unset
- **WHEN** `allow_topic` is not set
- **THEN** `team_repo_allowed` never calls `gh` and its answers are exactly those of the allow and deny rules

### Requirement: Zero-token status
`bin/team-status` SHALL report runs from `$TEAM_STATE_DIR` alone, without calling `gh` or `claude`, except for the scope section below: running runs first (with liveness from the pid), then `question`, handoff, blocked and failed, then the last 10 `pr` runs (all with `--all`) and the last librarian night. A run with `questions` above 0 SHALL show `questions=<n>`, a `question` run SHALL show its question text, and a line `questions  <open> open, <asked> asked` SHALL follow the run lines when any run asked. `--json` SHALL print the records with an `alive` field. When `config.json` exists and sets `allow_topic`, the text output SHALL end with a `scope` section naming the topic and listing the in-scope repos, resolved with the same function as the dispatcher, which MAY call `gh` read-only and SHALL never call `claude`; an owner whose search failed SHALL be named, the reason printed on stderr and the exit code SHALL be 1. With `--json`, with no config or with `allow_topic` unset, no scope section is printed and `gh` is not called. It SHALL exit 2 when the state directory does not exist.

#### Scenario: Mixed runs
- **WHEN** the state holds one live run, one failed and one pr record
- **THEN** the live run is listed first, then the failed one with its reason, then the pr with its URL, and neither `gh` nor `claude` is invoked

#### Scenario: Open and asked questions
- **WHEN** the state holds a `question` record with `questions` 2 and a `pr` record with `questions` 1
- **THEN** the `question` run is listed right after any running run with `questions=2` and its question text, and the summary line says `questions  1 open, 3 asked`

#### Scenario: Scope listed
- **WHEN** `allow_topic` is `claude-team` and the search finds `o/app` and `p/api`, both allowed
- **THEN** the output ends with a `scope` section naming `claude-team` and listing `o/app` and `p/api`, and `claude` is not invoked

#### Scenario: No topic configured
- **WHEN** `allow_topic` is unset or there is no `config.json`
- **THEN** no scope section is printed and `gh` is not invoked

## ADDED Requirements

### Requirement: Topic scope
When `allow_topic` is set, a repo SHALL be in scope only when `allow_repos` allows it, no deny rule matches, it is not archived and GitHub lists it with that topic. `bin/team-lib.sh` SHALL resolve the topic set with one `gh search repos --owner <owner> --topic <allow_topic> --json fullName,isArchived --limit 1000` per owner in `owners`, at most once per process, caching the answer in the directory the caller gave to `team_scope_init`. `team_repo_allowed` SHALL be the only gate: `team-dispatch`, `team-librarian` and `claude/hooks/team-chief-context.sh` SHALL use it with no scope logic of their own, so all three, and `team-status`, see the same repos. A failed search for an owner (non-zero exit, timeout, unparseable or malformed answer, or 1000 results) SHALL put no repo of that owner in scope: the lib SHALL log the owner and reason on stderr, `team_repo_allowed` SHALL exit 2 for that owner's repos, the failure SHALL be cached for the process with no retry, and the other owners SHALL still resolve. `team-dispatch` SHALL resolve the scope at the start of every tick that schedules work and exit 1 when it fails; `team-librarian` SHALL fail the night; the chief hook SHALL say the scope is unavailable and list no board.

#### Scenario: Topic present
- **WHEN** `allow_topic` is `claude-team`, `allow_repos` is `["o/*"]` and the search for `o` returns `o/app`
- **THEN** `team_repo_allowed o/app` succeeds

#### Scenario: Topic absent
- **WHEN** the search for `o` does not return `o/other`
- **THEN** `team_repo_allowed o/other` fails with exit 1 and the dispatcher skips its `ready` issues, the librarian drops its PRs and the chief board omits it

#### Scenario: Deny beats topic
- **WHEN** the search returns `o/secrets`, which `deny_repos` lists, and `o/engine`, which is `engine_repo`
- **THEN** `team_repo_allowed` fails for both and the search is not needed to decide it

#### Scenario: Archived repo
- **WHEN** the search returns `o/old` with `isArchived` true
- **THEN** `team_repo_allowed o/old` fails and `o/old` is not listed in scope

#### Scenario: API error fails closed
- **WHEN** the search for `p` exits non-zero, times out or returns malformed JSON while the search for `o` succeeds
- **THEN** stderr names `p` and the reason, `team_repo_allowed p/api` exits 2 even if `p/api` has the topic, `team_repo_allowed o/app` still succeeds, `team-dispatch` exits 1 with no engineer started for `p`, and no repo is treated as in scope because of the failure

#### Scenario: Result cap
- **WHEN** the search for an owner returns 1000 repos
- **THEN** it is treated as a failed search for that owner

#### Scenario: One search per owner per process
- **WHEN** `team_repo_allowed` is called for 20 repos of two owners in one process
- **THEN** `gh search repos` ran exactly twice, once per owner

#### Scenario: Same scope everywhere
- **WHEN** `o/app` carries the topic and `o/other` does not, and each has a `ready` issue and a merged PR with lessons
- **THEN** `team-dispatch --dry-run` lists only `o/app`'s issue, `team-librarian --dry-run` lists only `o/app`'s PR, the chief hook's board lists only `o/app`, and `team-status` lists `o/app` as the in-scope repo

#### Scenario: Case-insensitive match
- **WHEN** GitHub returns `O/App` and the config says `o/*`
- **THEN** `team_repo_allowed o/app` succeeds

#### Scenario: Topic removed
- **WHEN** a repo loses the topic and the next process runs
- **THEN** its `ready` issues are skipped and a handed-off run of it is not resumed, as for a denied repo

#### Scenario: Chief context
- **WHEN** the chief hook runs with `allow_topic` set
- **THEN** its config section names the topic and lists the in-scope repos, and says the scope is unavailable when a search failed
