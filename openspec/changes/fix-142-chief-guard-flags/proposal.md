## Why
- The chief write guard read `gh` and `git` words one by one and did not know which flags take a value, so it and `gh` could disagree about which word is a flag and which is a value. A guard that reads a command differently from the program it guards cannot enforce the repo scope, the label rule or the body-file scope.
- The guard listed what it refused and let every other flag through, so each new `gh` or `git` flag was allowed until someone noticed it.

## What changes
- `claude/hooks/team-chief-write-guard.sh` now holds the chief's `gh` and `git` checks. Each permitted `gh` subcommand has a table of the exact flags the chief needs, each marked as a switch or as taking a value, and the words are read the way `gh`'s parser (Go pflag) reads them: `--flag value`, `--flag=value`, `-Fvalue`, `-F=value` and grouped short flags. A flag that is not in the table is denied.
- `-R`/`--repo` may appear once. Every label value, body file, API method and API header is checked wherever it appears. `--` is refused for `gh`.
- `gh issue comment|edit` take issue numbers only; `gh issue create` takes no argument.
- A label the chief sets is a printable ASCII name with no space at either end; `REVIEWED` is refused in `--remove-label` too. Label filters on reads keep the earlier rule.
- `gh api` takes `--jq`, `--paginate`, `--slurp`, an `Accept` header and a GET method, and one endpoint with no `%`, no `.` or `..` segment, no empty segment, no placeholder, space or `#`.
- `git` takes a fixed set of read flags; a path argument may not be absolute or hold a `..` segment.
- The guard touches a guard hook. Afterwards the only commands newly allowed are other spellings of a command that was already allowed, which `gh` reads the same way (a glued short flag such as `-Ro/app`, a title or body whose text looks like a flag); many commands it allowed are now denied.
- An installed machine needs only `dnw-apply`.

## Non-goals
- No change to `bin/team-lib.sh`: the old `team_knowledge_bash_ok` stays there unused until a change that may edit that file removes it.
- No change to the file-tool scope, the `team-*` command checks or the chief agent card.
- No change to `docs/hooks.md` in this change (the owner limited the files); its guard card is updated in the follow-up that removes the old parser.
- The chief's `Read` tool and the `--body` text it may post stay as they are.
