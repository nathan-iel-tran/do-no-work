## ADDED Requirements

### Requirement: Merge guard pass-through
`guard/gh` SHALL act as `gh` when it is ahead of the real `gh` on `PATH`. The real `gh` SHALL be the first executable `gh` on `PATH` without the wrapper's marker line; with none it SHALL print `gh guard: no real gh on PATH` and exit 127. When `CLAUDECODE` is unset or empty, and for every command that is not a merge, it SHALL replace itself with the real `gh` and the unchanged arguments, so stdin, stdout, stderr, the terminal, signals and the exit code are the real `gh`'s.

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

### Requirement: Merge command detection
The wrapper SHALL treat `gh pr merge` as a merge, found by gh's own rule for the command word: flags and empty arguments are skipped, and a long flag or a two-character short flag written without `=` takes the next argument as its value. A flag gh would answer with help or an error is read the same way, and merges nothing either way.

#### Scenario: Disguised merges reach the wrapper
- **WHEN** an unreviewed PR 5 is merged with `sh -c 'gh pr merge 5'`, `echo pr merge 5 | xargs gh`, `env gh pr "merge" 5`, `echo fh pr merge 5 | tr f g | sh`, `gh pr -R o/r merge 5`, or a gh shell alias that runs `gh pr merge`
- **THEN** each exits 1 with `gh guard: refused:` and the real `gh pr merge` is never called

### Requirement: API merges refused
The wrapper SHALL treat `gh api` as a merge when any argument, body file (`--input <file>` or an `@<file>` field value) or stdin (body `-`) holds `mergePullRequest`, `enqueuePullRequest` or `enablePullRequestAutoMerge`, JSON bodies decoded first, or when an endpoint-shaped argument, percent-decoded, ends in `/merges`, or in `/pulls/<number>/merge` with a method, field or input flag. It SHALL refuse it with exit 1, naming `gh pr merge <number> --match-head-commit <head sha>`.

#### Scenario: API merges
- **WHEN** the command is `gh api -X PUT repos/o/r/pulls/5/merge`, `gh api repos/o/r/merges -f base=main -f head=x`, `gh api graphql -f query='mutation{mergePullRequest(...)}'`, the same mutation in an `--input` file with the name JSON-escaped, or the same on stdin with `--input -`
- **THEN** each exits 1 and the message names `gh pr merge`

#### Scenario: API reads still pass
- **WHEN** the command is `gh api repos/o/r/pulls/5/merge`, `gh api repos/o/r/pulls/5`, or `gh api graphql -f query='query{viewer{login}}'` with the body on stdin
- **THEN** the real `gh` receives the same arguments and stdin

#### Scenario: Unreadable body
- **WHEN** a body file is not a regular file, or `jq` is missing
- **THEN** the call exits 1

### Requirement: Alias merges refused
The wrapper SHALL read `gh alias list` when the command word is not a core gh command. An alias whose expansion is `gh pr merge` or a merging `gh api` SHALL be refused with exit 1, naming `gh pr merge <number> --match-head-commit <head sha>`. An expansion starting with `!` is not classified: the `gh` it starts reaches the wrapper again. When `gh alias list` cannot be read it SHALL exit 1.

#### Scenario: Alias for a merge
- **WHEN** the command is `gh mm 5` where `mm` is an alias for `pr merge`
- **THEN** it exits 1 and the message names `gh pr merge`

### Requirement: Merge conditions
The wrapper SHALL run `gh pr merge` only when exactly one pull request is named, `--match-head-commit` appears once and equals the head `gh pr view` reports, the pull request carries `REVIEWED` in any letter case, and it reports at least one check, each green. Per workflow and check name the run that counts is one not yet completed, else the latest; green is completed with `success`, `neutral` or `skipped`. Otherwise it SHALL exit 1 with `gh guard: refused:` and the reason.

#### Scenario: Reviewed, green and pinned
- **WHEN** the command is `gh pr merge 5 -R o/r --squash --match-head-commit <head>` and PR 5 has that head, `REVIEWED` and one successful check
- **THEN** the real `gh` receives the same arguments

#### Scenario: Refused merges
- **WHEN** the merge has no pull request, two pull requests, no `--match-head-commit`, two of them, one that is not the live head, a PR without `REVIEWED`, or a failed, pending or missing check
- **THEN** each exits 1 naming the reason and the real `gh pr merge` is never called

#### Scenario: Same check name in two workflows
- **WHEN** `test` failed in workflow `release` and a later `test` succeeded in workflow `ci`
- **THEN** the merge is refused naming `test`

### Requirement: Merge flags
The wrapper SHALL parse the `gh pr merge` arguments under gh's flag forms (`--flag value`, `--flag=value`, clustered short flags, `--`) and SHALL exit 1 with `gh guard: refused:` on `--admin` or `--auto` in any form and on any flag outside the `gh pr merge` set.

#### Scenario: Refused flags
- **WHEN** the merge has `--admin`, `--admin=false`, `--auto` or an unknown flag
- **THEN** each exits 1 naming the flag and the real `gh pr merge` is never called

### Requirement: Merge guard dial and unreadable state
Every merge SHALL be refused with exit 1 when `~/.claude/autonomy-level` holds `less` or exists and cannot be read, and a `gh pr merge` SHALL be refused when `jq` is missing or `gh pr view` cannot be read. A `gh pr merge` whose last help flag is a bare `--help` or `-h`, or whose last `--disable-auto` is bare, merges nothing and SHALL pass through; with a value (`--disable-auto=false`) it is checked as a merge.

#### Scenario: Dial is less
- **WHEN** `~/.claude/autonomy-level` holds `less` and the merge is reviewed, green and pinned
- **THEN** it exits 1 naming the autonomy level

#### Scenario: Help
- **WHEN** the command is `gh pr merge --help`
- **THEN** the real `gh` receives it

#### Scenario: Disable-auto switched off
- **WHEN** the command is `gh pr merge 5 --squash --disable-auto=false`
- **THEN** it exits 1 for the missing `--match-head-commit`

### Requirement: Routing-only review red
One non-green check SHALL be tolerated: a failed `claude-review / review` that is the only non-green check, whose details link ends in a job id, whose failure annotations are only the `needs-human` routing message with `land.sh`'s routing codes (plus the runner's exit-code line), on a head with a successful `independent-review` status created by a user. The codes and the annotation filter SHALL be the same text as in `claude/skills/land/land.sh`. Unreadable annotations or statuses SHALL refuse.

#### Scenario: Routing red
- **WHEN** the only non-green check is a failed `claude-review / review` whose annotations are `not auto-approved, labelled needs-human: t2` and `Process completed with exit code 1.`, and the head has a successful `independent-review` status from a user
- **THEN** the merge runs
- **AND** with an annotation naming `important`, with no such status, or with a second red check, it is refused

### Requirement: Push action guard
`guard/pre-push` SHALL run as the `pre-push` hook of an enrolled repository and read the ref lines git writes to its stdin. When `CLAUDECODE` is set and not empty it SHALL exit 1 with `pre-push guard: refused:` and the reason when any line's remote ref is `refs/heads/main` or `refs/heads/master`, update or delete, on any remote not listed. Every other ref, force pushes included, SHALL pass. When `CLAUDECODE` is unset or empty it SHALL refuse nothing.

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
A remote SHALL be listed when the URL git passes as the hook's second argument, with its scheme, user, trailing `/` and `.git` dropped and an scp-form `host:path` read as `host/path`, equals a line of `~/.claude/hooks/direct-main-repos` normalised the same way. On a listed remote a `main` or `master` line SHALL pass only when it is not a delete and the remote's old commit is absent or an ancestor of the new one.

#### Scenario: Listed repository
- **WHEN** the remote URL is listed in `~/.claude/hooks/direct-main-repos`
- **THEN** a fast-forward of `main` succeeds
- **AND** a forced rewrite of `main` and a delete of `main` are refused

### Requirement: Chained pre-push hook
The shim SHALL pass `--chained <path>` followed by git's own arguments. After it has not refused, `guard/pre-push` SHALL run the chained hook, when that file is executable, with git's arguments and the same stdin, and exit with the chained hook's exit code; with no chained hook it SHALL exit 0.

#### Scenario: Chained hook
- **WHEN** the repository had a `pre-push` hook before it was enrolled
- **THEN** that hook still runs on every allowed push with the same arguments and ref lines, and its non-zero exit still fails the push
