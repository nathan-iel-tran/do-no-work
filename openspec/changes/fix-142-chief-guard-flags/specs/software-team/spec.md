## ADDED Requirements

### Requirement: Chief gh and git flags are an allowlist
`team-chief-write-guard` SHALL read the words of a chief `gh` command the way `gh` reads them (`--flag value`, `--flag=value`, `-Fvalue`, `-F=value`, grouped short flags, a value flag taking the next word whatever it looks like) and SHALL deny any flag that is not in the table for that subcommand, a switch given a value, a value flag with no value, and `--`. This SHALL replace the deny list of flags in the earlier guard, and it narrows `Chief of staff session`: the `similar read flags` of `gh api` are exactly `--jq`/`-q`, `--paginate`, `--slurp`, `-H`/`--header` and `-X`/`--method`. `Chief gh writes name an allowed repo` stays in force.

The tables SHALL be: `issue create` `-R`/`--repo`, `-t`/`--title`, `-b`/`--body`, `-F`/`--body-file`, `-l`/`--label`; `issue comment` `-R`, `-b`, `-F`; `issue edit` `-R`, `-t`, `-b`, `-F`, `--add-label`, `--remove-label`; `issue view` and `pr view` `-R`, `-c`/`--comments`, `--json`, `-q`/`--jq`; `issue list` and `pr list` `-R`, `-l`/`--label`, `-s`/`--state`, `-L`/`--limit`, `-S`/`--search`, `-a`/`--assignee`, `-A`/`--author`, `--json`, `-q`/`--jq`, and for `issue list` `-m`/`--milestone`, for `pr list` `-B`/`--base`, `-H`/`--head`, `-d`/`--draft`; `search issues` `-R`, `--label`, `--state`, `-L`/`--limit`, `--sort`, `--order`, `--assignee`, `--author`, `--created`, `--updated`, `--closed`, `--match`, `--language`, `--milestone`, `--include-prs`, `--json`, `-q`/`--jq`; `search code` `-R`, `--language`, `--filename`, `--extension`, `--match`, `-L`/`--limit`, `--json`, `-q`/`--jq`.

Every occurrence of a checked value SHALL be checked, not only the last. `-R`/`--repo` SHALL appear at most once and be one plain `owner/repo`. A label value SHALL hold no double quote, and `REVIEWED` in any case SHALL be denied as an item of `--label`, `--add-label` and `--remove-label`. A label the chief sets (`issue create --label`, `issue edit --add-label|--remove-label`) SHALL be a comma list of non-empty names of printable ASCII with no space at either end; a label used as a filter by `issue list`, `pr list` and `search issues` has no further limit. A body file SHALL resolve inside `knowledge.write_paths`, the staging file or the chief scratch directory. `issue create` SHALL take no argument and `issue comment|edit` only issue numbers.

`gh api` SHALL take exactly one endpoint `repos/<owner>/<repo>[/<segment>...][?<query>]` with no empty, `.` or `..` segment, no `..` anywhere, and no `%`, `{`, `}`, `#` or space; the path SHALL hold no `:` and the query no second `?`. Other characters of a real file path (`[`, `(`, `+`, `,`, non-ASCII names) SHALL be allowed. A header SHALL be `Accept` and a method `GET`.

A chief `git` command SHALL be one of `status`, `log`, `show`, `diff`, `rev-parse`, `ls-files`, `ls-tree`, `describe`, `shortlog` with only the read flags in the guard's table, spelled in full, and SHALL be denied when an argument is an absolute path or holds a `..` path segment.

#### Scenario: A value that looks like a flag
- **WHEN** the chief runs `gh issue create -R <allowed repo> --title -l --body-file <file outside the scope>`
- **THEN** the guard reads `-l` as the title, checks the body file and denies the call

#### Scenario: Repo named twice
- **WHEN** the chief runs `gh issue create -R <allowed repo> --title x -R <allowed repo>`
- **THEN** the guard denies the call

#### Scenario: Flag not in the table
- **WHEN** the chief runs `gh issue comment -R <allowed repo> 12 --edit-last --body x`
- **THEN** the guard denies the call

#### Scenario: Glued short flag
- **WHEN** the chief runs `gh issue create -R<allowed repo> -tx -F<scratch file>`
- **THEN** the guard allows the call

#### Scenario: Card commands
- **WHEN** the chief runs `gh issue edit -R <allowed repo> 12 --add-label ready --remove-label question`
- **THEN** the guard allows the call

#### Scenario: Encoded endpoint
- **WHEN** the chief runs `gh api repos/o/app/%2e%2e/%2e%2e/user`
- **THEN** the guard denies the call

#### Scenario: Endpoint of a real file path
- **WHEN** the chief runs `gh api 'repos/o/app/contents/src/routes/[slug]/+page.svelte'`
- **THEN** the guard allows the call

#### Scenario: Label filter with a slash
- **WHEN** the chief runs `gh issue list -R o/app --label kind/bug`
- **THEN** the guard allows the call

#### Scenario: git path outside the checkout
- **WHEN** the chief runs `git diff /etc/hosts /dev/null`
- **THEN** the guard denies the call

#### Scenario: git flag not in the table
- **WHEN** the chief runs `git diff --no-index a b`
- **THEN** the guard denies the call
