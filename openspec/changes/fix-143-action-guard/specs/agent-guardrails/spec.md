## ADDED Requirements

### Requirement: Merge guard pass-through
`guard/gh` SHALL act as `gh` when it is ahead of the real `gh` on `PATH`. The real `gh` SHALL be the first executable `gh` on `PATH` without the wrapper's marker line; with none it SHALL print `gh guard: no real gh on PATH` and exit 127. When `CLAUDECODE` is unset or empty, and for every command it lets through, it SHALL replace itself with the real `gh` and the unchanged arguments, so stdin, stdout, stderr, the terminal, signals and the exit code are the real `gh`'s.

#### Scenario: Pass-through
- **WHEN** `CLAUDECODE=1` and the command is `gh issue list`, `gh pr view 5` or `gh pr comment 5 --body merge`, with input on stdin and the real `gh` exiting 7
- **THEN** the real `gh` receives the same arguments and stdin, and the exit code is 7

#### Scenario: Outside a session
- **WHEN** `CLAUDECODE` is unset and the command is `gh pr merge 5 --admin`
- **THEN** the real `gh` receives it unchanged

#### Scenario: Two copies of the wrapper
- **WHEN** `PATH` holds two copies of the wrapper ahead of the real `gh`
- **THEN** the command reaches the real `gh` once

#### Scenario: No real gh
- **WHEN** `PATH` holds only the wrapper
- **THEN** it prints `gh guard: no real gh on PATH` and exits 127

### Requirement: Command position
In a session the wrapper SHALL read the command only from the first two arguments and SHALL NOT work out which command gh would find behind flags. With more than one argument it SHALL exit 1 with `gh guard: refused:` when the first argument is empty or starts with `-`, and when the first is `pr` and the second is empty or starts with `-`. A call with no argument, a lone flag and `gh pr` alone SHALL pass.

#### Scenario: A flag before the command
- **WHEN** the command is `gh --help pr merge 5 --admin --help=false`, `gh pr --help merge 5 --help=false`, `gh pr -R o/r merge 5` or `gh "" pr merge 5`, on a pull request that is reviewed, green and pinned
- **THEN** each exits 1 and the real `gh` is never called

#### Scenario: Disguised merges reach the wrapper
- **WHEN** an unreviewed PR 5 is merged with `sh -c 'gh pr merge 5'`, `echo pr merge 5 | xargs gh`, `env gh pr "merge" 5` or `echo fh pr merge 5 | tr f g | sh`
- **THEN** each exits 1 with `gh guard: refused:` and the real `gh pr merge` is never called

### Requirement: Listed commands pass at once
The wrapper SHALL hold a list of gh command and subcommand pairs that cannot merge. When the first two arguments are a listed pair it SHALL pass the call through without reading the gh aliases. The list SHALL hold only pairs gh has had since long before this change, and SHALL cover the pairs the repo's own scripts, skills and agents run; a newer one such as `gh pr revert` passes through the alias check instead.

#### Scenario: Listed pair
- **WHEN** the command is `gh pr view 5`, `gh issue list` or `gh auth git-credential get` and `gh alias list` would fail
- **THEN** the real `gh` receives the same arguments

#### Scenario: Unlisted pr subcommand
- **WHEN** the command is `gh pr revert 5` and no alias is nested under `pr`
- **THEN** the real `gh` receives the same arguments after one `gh alias list`

### Requirement: Unlisted commands and aliases
For any other command the wrapper SHALL read `gh alias list` and exit 1 when it cannot. It SHALL exit 1 when an alias name is not one or two plain words. It SHALL exit 1 when an alias named by the first argument, or nested under it, is not shown harmless: its expansion holds no `$` and its first two words are a listed pair. Shell aliases, aliases of aliases and block-style expansions are therefore refused. Otherwise the call SHALL pass.

#### Scenario: Alias that could merge
- **WHEN** the command is `gh mm 5` where `mm` is `pr merge`, `gh am 5` where `am` is `api -X PUT repos/o/r/pulls/$1/merge`, `gh p merge 5` where `p` is `pr $1`, or `gh pr ship 5` where `pr ship` is `pr merge`
- **THEN** each exits 1 naming the alias and the real `gh` is called only for `alias list`

#### Scenario: Harmless alias and extension
- **WHEN** the command is `gh co 5` where `co` is `pr checkout`, or `gh frob 5` where `frob` is not an alias
- **THEN** the real `gh` receives the same arguments

### Requirement: API merges refused
A `gh api` call with no argument that is or begins a method, field or input flag (`-X`, `--method`, `-f`, `--raw-field`, `-F`, `--field`, `--input`, alone, with a value attached or inside a group of short flags) is a read and SHALL pass unchanged. Every other `gh api` call is a write and SHALL pass only in the one form the wrapper reads in full; anything else SHALL exit 1, naming that form and the accepted `gh pr merge` form. The wrapper SHALL decode nothing and SHALL open no request body.

The accepted write form is `gh api` followed, in any order, by whole arguments from this list only: `-X` or `--method` with a value; `-f`, `--raw-field`, `-F` or `--field` with a value; `--input` with a value; `-H` or `--header` with a value; `-q` or `--jq` with a value; `--paginate`, `-i`, `--include`, `--silent`; and exactly one endpoint. A flag that takes a value takes the next argument whatever it looks like. The endpoint SHALL be segments of letters, digits, `.`, `_` and `-` joined by single `/`, with an optional leading `/`, no segment `.` or `..`, and so no query, fragment, host, percent-encoding, backslash or placeholder. An endpoint that is, in any letter case, `repos/<owner>/<repo>/pulls/<n>/merge`, `repos/<owner>/<repo>/merges`, `repositories/<id>/pulls/<n>/merge` or `repositories/<id>/merges` SHALL be refused. Field values and the request body are data and are not inspected. Any `gh api` call, read or write, with an argument that holds `x-http-method` in any letter case SHALL be refused, so a header cannot change the method the wrapper read.

When the endpoint is `graphql` in any letter case, the call SHALL also carry its document exactly once, as `-f query=<document>` or `--raw-field query=<document>`, with no `--input`, no typed `query` field and no field whose key begins `query[`. The document SHALL begin, after optional white space, with `query` or `{`, and SHALL hold neither `mutation` nor `subscription` in any letter case. No mutation is on the list: this repository's own commands send none.

#### Scenario: API merges
- **WHEN** the command is `gh api -X PUT repos/o/r/pulls/5/merge`, `gh api repos/o/r/merges -f base=main -f head=x`, `gh api -X POST repositories/123/merges`, `gh api -X PUT repositories/123/pulls/5/merge`, a read with an `X-HTTP-Method-Override` header, or `gh api graphql -f query='mutation{...}'` for any mutation
- **THEN** each exits 1 and the message names `gh pr merge`

#### Scenario: Write the wrapper cannot read in full
- **WHEN** a write's endpoint holds a `%`, a `?`, a host, a backslash, a `{placeholder}`, an empty segment or a `.` or `..` segment, or the call has two endpoints, a flag joined to its value, a group of short flags or a flag not on the list
- **THEN** the call exits 1 and the real `gh` is never called

#### Scenario: GraphQL document the wrapper cannot read
- **WHEN** a `graphql` call gives its document with `-F`, from a file, with `--input`, on stdin or twice, or the document does not start with `query` or `{`
- **THEN** the call exits 1 and the real `gh` is never called

#### Scenario: Reads pass
- **WHEN** the command is `gh api repos/o/r/pulls/5/merge`, `gh api 'repos/o/r/contents/a?ref=x' -H 'Accept: application/vnd.github.raw' --jq .sha` or `gh api --paginate repos/o/r/issues/5/comments`
- **THEN** the real `gh` receives the same arguments

#### Scenario: This repository's writes pass
- **WHEN** the command is `gh api -X POST repos/o/r/git/refs -f ref=refs/heads/x -f sha=abc`, `gh api -X PUT repos/o/r/contents/a/b.yml --input -` with a body on stdin, `gh api repos/o/r/statuses/<sha> -f state=success`, `gh api markdown -f mode=gfm -F text=@file`, `gh api repos/o/r/issues/comments/12 -X PATCH --input -`, or `gh api graphql -f query='query(...){...}' -f o=o -F p=5`
- **THEN** the real `gh` receives the same arguments and the same stdin

#### Scenario: Field values are data
- **WHEN** a write to an accepted endpoint has a field value that spells a merge route, a dot segment, a percent sign, a backslash or the word `mutation`
- **THEN** the real `gh` receives the same arguments

### Requirement: Accepted merge form
In a session `gh pr merge` SHALL run only as `gh pr merge <number>` followed, in any order, by these whole arguments and no others: `--squash`, `--merge`, `--rebase`, `--delete-branch`, `-R <owner/repo>` or `--repo <owner/repo>`, and `--match-head-commit <sha>` exactly once. The number SHALL be digits without a leading zero. Any other argument (`--admin`, `--auto`, `--help`, a `--flag=value` form, clustered short flags, `--`, a second pull request, a URL or branch name) SHALL exit 1 with `gh guard: refused:` and the accepted form.

#### Scenario: Reviewed, green and pinned
- **WHEN** the command is `gh pr merge 5 -R o/r --squash --match-head-commit <head>` and PR 5 has that head, `REVIEWED` and one successful check
- **THEN** the real `gh` receives the same arguments

#### Scenario: Refused forms
- **WHEN** a reviewed, green, pinned merge also carries `--admin`, `--admin=false`, `--auto`, `--help`, `-s`, `--match-head-commit=<head>`, `--` or a second number, or names the pull request by URL
- **THEN** each exits 1 and the real `gh pr merge` is never called

### Requirement: Merge conditions
An accepted merge SHALL run only when `--match-head-commit` equals the head `gh pr view` reports, the pull request carries `REVIEWED` in any letter case, and it reports at least one check with none blocking. A check blocks when it is not completed, or when its result is not `success`, `neutral` or `skipped` and no completed `success` of the same workflow and check name has a higher Actions run id. Otherwise the wrapper SHALL exit 1 with `gh guard: refused:` and the reason.

#### Scenario: Refused merges
- **WHEN** the pin is not the live head, the PR lacks `REVIEWED`, or a check failed, is pending or is missing
- **THEN** each exits 1 naming the reason and the real `gh pr merge` is never called

#### Scenario: A later skipped run
- **WHEN** `test` failed in run 1 and a `test` of the same workflow was skipped in run 2
- **THEN** the merge is refused naming `test`

#### Scenario: Same check name in two workflows
- **WHEN** `test` failed in workflow `release` and a later `test` succeeded in workflow `ci`
- **THEN** the merge is refused naming `test`

### Requirement: Merge guard dial and unreadable state
A `gh pr merge` SHALL be refused with exit 1 when `~/.claude/autonomy-level` holds `less` or exists and cannot be read, when `jq` is missing, or when `gh pr view` fails or returns something that cannot be parsed. Text the real `gh` writes to stderr while the pull request is read SHALL be shown, not parsed.

#### Scenario: Dial is less
- **WHEN** `~/.claude/autonomy-level` holds `less` and the merge is reviewed, green and pinned
- **THEN** it exits 1 naming the autonomy level

### Requirement: Routing-only review red
One blocking check SHALL be tolerated: a failed `claude-review / review` that is the only blocking check, whose details link ends in a job id, whose failure annotations are only the `needs-human` routing message with `land.sh`'s routing codes (plus the runner's exit-code line), on a head with a successful `independent-review` status created by a user. The codes and the annotation filter SHALL be the same text as in `claude/skills/land/land.sh`. Unreadable annotations or statuses SHALL refuse.

#### Scenario: Routing red
- **WHEN** the only blocking check is a failed `claude-review / review` whose annotations are `not auto-approved, labelled needs-human: t2` and `Process completed with exit code 1.`, and the head has a successful `independent-review` status from a user
- **THEN** the merge runs
- **AND** with an annotation naming `important`, with no such status, or with a second red check, it is refused

### Requirement: Push action guard
`guard/pre-push` SHALL run as the `pre-push` hook of an enrolled repository and read the ref lines git writes to its stdin. When `CLAUDECODE` is set and not empty it SHALL exit 1 with `pre-push guard: refused:` and the reason when any line's remote ref is `refs/heads/main` or `refs/heads/master`, update or delete, on any remote not listed. Every other ref, force pushes included, SHALL pass. When `CLAUDECODE` is unset or empty it SHALL refuse nothing. A refusal SHALL name the remote without the user part of its URL. The local object name, the remote ref and the remote object name SHALL be read as the last three space-separated fields of a line, because the local name before them is the source as it was written and may hold spaces. In a session, a line whose last three fields are not an object name, a ref beginning `refs/` and an object name SHALL be refused, not skipped.

#### Scenario: Source written with spaces
- **WHEN** an agent session pushes to `main` from a source whose written form holds a space
- **THEN** the push is refused on an unlisted remote, and on a listed remote a fast-forward passes and a rewrite is refused

#### Scenario: Ref line the hook cannot read
- **WHEN** a ref line has fewer than four fields, a field that is not an object name where one belongs, or a remote ref that does not begin `refs/`
- **THEN** the hook exits 1 with `pre-push guard: refused:`

#### Scenario: Default branch refused
- **WHEN** an agent session runs `git push origin HEAD:main`, `git push origin feature:master`, `git push origin :main` or a push whose configured refspec or upstream sends the branch to `main`
- **THEN** git reports the push as rejected by the hook and the remote's ref is unchanged

#### Scenario: Other branches
- **WHEN** an agent session pushes `feature`, or force-pushes `feature` after a rewrite
- **THEN** the push succeeds

#### Scenario: Outside a session
- **WHEN** `CLAUDECODE` is unset and the push updates `main`
- **THEN** the push succeeds

### Requirement: Push guard dial
In an agent session `guard/pre-push` SHALL refuse every push with exit 1 when `~/.claude/autonomy-level` holds `less` or exists and cannot be read.

#### Scenario: Dial is less
- **WHEN** `~/.claude/autonomy-level` holds `less` and an agent session pushes `feature`
- **THEN** the push is rejected by the hook

### Requirement: Listed direct-main repositories
A remote SHALL be listed when the URL git passes as the hook's second argument, with its scheme, the user part before the host, a trailing `/` and `.git` dropped and an scp-form `host:path` read as `host/path`, equals a line of `~/.claude/hooks/direct-main-repos` normalised the same way. On a listed remote a `main` or `master` line SHALL pass only when it is not a delete and the remote's old commit is absent or an ancestor of the new one.

#### Scenario: Listed repository
- **WHEN** the remote URL is listed in `~/.claude/hooks/direct-main-repos`
- **THEN** a fast-forward of `main` succeeds
- **AND** a forced rewrite of `main` and a delete of `main` are refused

#### Scenario: An at sign in the path
- **WHEN** the remote URL is `https://example.com/a@github.com/o/kb` and `https://github.com/o/kb` is listed
- **THEN** the remote is not listed

### Requirement: Chained pre-push hook
The shim SHALL pass `--chained <path>` followed by git's own arguments. After it has not refused, `guard/pre-push` SHALL run the chained hook, when that file is executable, with git's arguments and the same stdin, and exit with the chained hook's exit code; with no chained hook it SHALL exit 0.

#### Scenario: Chained hook
- **WHEN** the repository had a `pre-push` hook before it was enrolled
- **THEN** that hook still runs on every allowed push with the same arguments and ref lines, and its non-zero exit still fails the push
