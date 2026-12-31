## Why
- The chief write guard read `gh` and `git` words one by one and did not know which flags take a value, so it and `gh` could disagree about which word is a flag and which is a value. A guard that reads a command differently from the program it guards cannot enforce the repo scope, the label rule or the body-file scope.
- The guard listed what it refused and let every other flag through, so each new `gh` or `git` flag was allowed until someone noticed it.

## What changes
- `claude/hooks/team-chief-write-guard.sh` now holds the chief's `gh` and `git` checks. Each permitted `gh` subcommand has a table of the exact flags the chief needs, each marked as a switch or as taking a value, and the words are read the way `gh`'s parser (Go pflag) reads them: `--flag value`, `--flag=value`, `-Fvalue`, `-F=value` and grouped short flags. A flag that is not in the table is denied.
- Every `gh` read, search and write names one allowed repo: `-R`/`--repo` is required and may appear once, and the repo in a `gh api` endpoint passes the same check. A denied repo, the engine repo, the config repo and a repo outside `allow_repos` are refused for reads too. The chief card names no other repo to read, so there is no exception.
- Every label value, body file, API method and API header is checked wherever it appears. `--body-file` may appear once. `--` is refused for `gh`.
- `gh issue view|comment|edit` and `gh pr view` take numbers only; `gh issue create`, `gh issue list` and `gh pr list` take no argument and the lists take no `--search`.
- The labels the chief may write are an allowlist taken from the chief card: it may add `ready`, `needs-human`, `role:design` and `epic` and remove `question` and `needs-human`. Label filters on reads keep the earlier rule.
- A `--jq` program holding `env` is refused, so it cannot read the environment.
- A Bash command over 2048 bytes or 64 words is denied before it is split, and a tool call over 1 MiB is denied, so the guard cannot outlast the 30 s hook timeout, after which the call would go through. Measured worst case just under the caps: 0.6 s on bash 5.2 and 0.7 s on bash 3.2, in a UTF-8 locale.
- `gh api` takes `--jq`, `--paginate`, `--slurp`, an `Accept` header and a GET method, and one endpoint with no `%`, no `.` or `..` segment, no empty segment, no placeholder, space or `#`.
- `git` takes a fixed set of read flags; a path argument may not be absolute or hold a `..` segment.
- The guard touches a guard hook. Afterwards the only commands newly allowed are other spellings of a command that was already allowed, which `gh` reads the same way (a glued short flag such as `-Ro/app`, a title or body whose text looks like a flag); many commands it allowed are now denied.
- `claude/agents/chief.md` tells the chief that every `gh` call names its repo with `-R`, which labels it may add and remove and that text over 2 KB goes in `--body-file`; its `gh pr list` and `gh pr view` examples carry `-R`. `docs/hooks.md` describes the guard as it now is.
- `tests/team_knowledge_test.sh`: the two cases that read with no `-R` or from a denied repo now expect a deny, each with the scoped allow beside it.
- An installed machine needs only `dnw-apply`.

## Non-goals
- No change to `bin/team-lib.sh`: `team_knowledge_bash_ok` still checks the `team-*` commands; only its `gh` and `git` branches are no longer reached from the guard, and they stay until a change that may edit that file removes them.
- No change to the file-tool scope or the `team-*` command checks.
- The chief's `Read` tool and the `--body` text it may post stay as they are.
