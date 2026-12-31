## ADDED Requirements

### Requirement: Chief gh flags are read as gh reads them
`team-chief-write-guard` SHALL read a chief `gh` command as `gh` does (`--flag value`, `--flag=value`, `-Fvalue`, `-F=value`, grouped short flags, a value flag taking the next word whatever it looks like) and SHALL deny a flag not in the table for its subcommand, a switch given a value, a value flag with no value, and `--`. With the requirements below it replaces the `gh` and `git` rules of `Chief command allowlist` (change `feat-46-chief-knowledge`); that requirement's `team-*` rules stay.

#### Scenario: A value that looks like a flag
- **WHEN** the chief runs `gh issue create -R <allowed repo> --title -l --body-file <file outside the scope>`
- **THEN** the guard reads `-l` as the title, checks the body file and denies the call

#### Scenario: Flag not in the table
- **WHEN** the chief runs `gh issue comment -R <allowed repo> 12 --edit-last --body x`
- **THEN** the guard denies the call

#### Scenario: Glued short flag
- **WHEN** the chief runs `gh issue create -R<allowed repo> -tx -F<scratch file>`
- **THEN** the guard allows the call

### Requirement: Chief gh write flag tables
The write tables SHALL be: `issue create` `-R`/`--repo`, `-t`/`--title`, `-b`/`--body`, `-F`/`--body-file`, `-l`/`--label` and no argument; `issue comment` `-R`, `-b`, `-F`; `issue edit` `-R`, `-t`, `-b`, `-F`, `--add-label`, `--remove-label`; `comment` and `edit` SHALL take issue numbers only. `-F` SHALL appear at most once and resolve inside `knowledge.write_paths`, the staging file or the chief scratch directory.

#### Scenario: Card commands
- **WHEN** the chief runs `gh issue edit -R <allowed repo> 12 --add-label ready --remove-label question`
- **THEN** the guard allows the call

#### Scenario: Body file given twice
- **WHEN** the chief runs `gh issue create -R <allowed repo> -F <scratch file> -F <scratch file>`
- **THEN** the guard denies the call

### Requirement: Chief gh read flag tables
`issue view` and `pr view` SHALL take `-R`, `-c`/`--comments`, `--json`, `-q`/`--jq` and numbers only. `issue list` and `pr list` SHALL take `-R`, `-l`/`--label`, `-s`/`--state`, `-L`/`--limit`, `-a`/`--assignee`, `-A`/`--author`, `--json`, `-q`, no argument and no `-S`/`--search`; `issue list` also `-m`/`--milestone`; `pr list` also `-B`/`--base`, `-H`/`--head`, `-d`/`--draft`. A `--jq` program SHALL NOT hold `env` in any case.

#### Scenario: List with a search text
- **WHEN** the chief runs `gh issue list -R <allowed repo> --search x`
- **THEN** the guard denies the call

#### Scenario: View by URL
- **WHEN** the chief runs `gh pr view -R <allowed repo> https://github.com/other/repo/pull/1`
- **THEN** the guard denies the call

#### Scenario: jq program that reads the environment
- **WHEN** the chief runs `gh issue view -R <allowed repo> 12 --json title --jq env`
- **THEN** the guard denies the call

### Requirement: Chief gh search flag tables
`search issues` SHALL take `-R`, `--label`, `--state`, `-L`/`--limit`, `--sort`, `--order`, `--assignee`, `--author`, `--created`, `--updated`, `--closed`, `--match`, `--language`, `--milestone`, `--include-prs`, `--json`, `-q`/`--jq`; `search code` `-R`, `--language`, `--filename`, `--extension`, `--match`, `-L`/`--limit`, `--json`, `-q`. No word of a search or list command SHALL hold a `repo:`, `org:` or `user:` qualifier, `OR` or a parenthesis.

#### Scenario: Search that names another repo
- **WHEN** the chief runs `gh search issues -R <allowed repo> repo:other/repo bug`
- **THEN** the guard denies the call

### Requirement: Chief gh reads and writes name an allowed repo
Every `gh` subcommand in the tables, read or write, SHALL carry exactly one `-R`/`--repo` holding one plain `owner/repo` that matches `allow_repos` and is not in `deny_repos`, the engine repo or the private config repo; the repo of a `gh api` endpoint SHALL pass the same check. No other repo is readable. This replaces `Chief gh writes name an allowed repo` (change `fix-104-chief-guard-repo-check`) and narrows `Chief of staff session` to repos in scope.

#### Scenario: Repo named twice
- **WHEN** the chief runs `gh issue create -R <allowed repo> --title x -R <allowed repo>`
- **THEN** the guard denies the call

#### Scenario: Read of a repo outside the scope
- **WHEN** the chief runs `gh issue view -R <denied, engine, config or foreign repo> 12`, `gh api repos/<such a repo>/contents/README.md` or `gh issue list` with no `-R`
- **THEN** the guard denies the call

### Requirement: Chief label allowlist
A label the chief adds (`issue create --label`, `issue edit --add-label`) SHALL be one of `ready`, `needs-human`, `role:design`, `epic`, and one it removes (`issue edit --remove-label`) one of `question`, `needs-human`; each item of a comma list is matched exactly and every other label is denied. A label value SHALL hold no double quote. A label filter on `issue list`, `pr list` and `search issues` SHALL only not be `REVIEWED` in any case.

#### Scenario: Label the chief may not set
- **WHEN** the chief runs `gh issue edit -R <allowed repo> 12 --add-label large-pr`, `--add-label claimed:eng`, `--add-label bug`, `--add-label REVIEWED` or `--remove-label ready`
- **THEN** the guard denies the call

#### Scenario: Label filter with a slash
- **WHEN** the chief runs `gh issue list -R <allowed repo> --label kind/bug`
- **THEN** the guard allows the call

### Requirement: Chief gh api endpoint
`gh api` SHALL take `--jq`/`-q`, `--paginate`, `--slurp`, an `Accept` `-H`/`--header`, a `GET` `-X`/`--method` and exactly one endpoint `repos/<owner>/<repo>[/<segment>...][?<query>]` with no empty, `.` or `..` segment, no `..` anywhere and no `%`, `{`, `}`, `#` or space; the path SHALL hold no `:` and the query no second `?`. Other characters of a real file path SHALL be allowed.

#### Scenario: Encoded endpoint
- **WHEN** the chief runs `gh api repos/o/app/%2e%2e/%2e%2e/user`
- **THEN** the guard denies the call

#### Scenario: Endpoint of a real file path
- **WHEN** the chief runs `gh api 'repos/o/app/contents/src/routes/[slug]/+page.svelte'`
- **THEN** the guard allows the call

### Requirement: Chief command size caps
The guard SHALL deny a chief Bash command longer than 2048 bytes before it splits it and one of more than 64 words before it parses them, whatever program the command names, and SHALL deny a chief tool call whose hook input is larger than 1048576 bytes. Long text belongs in `--body-file`. The caps keep the guard inside the hook timeout, after which the call would go through unchecked.

#### Scenario: Command over the size cap
- **WHEN** the chief runs a command of 2049 bytes or of 65 words
- **THEN** the guard denies the call

#### Scenario: Tool call over the input cap
- **WHEN** the chief makes a Write call whose hook input is 1048577 bytes or more
- **THEN** the guard denies the call

### Requirement: Chief git read flags
A chief `git` command SHALL be one of `status`, `log`, `show`, `diff`, `rev-parse`, `ls-files`, `ls-tree`, `describe`, `shortlog` with only the read flags in the guard's table, spelled in full, and SHALL be denied when an argument is an absolute path or holds a `..` path segment.

#### Scenario: git path outside the checkout
- **WHEN** the chief runs `git diff /etc/hosts /dev/null`
- **THEN** the guard denies the call

#### Scenario: git flag not in the table
- **WHEN** the chief runs `git diff --no-index a b`
- **THEN** the guard denies the call
