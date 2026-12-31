## MODIFIED Requirements

### Requirement: Merge gate
`gate-self-merge` SHALL identify `gh pr merge` from the shell words of the command, after quote and escape removal, inside wrappers, `bash -c`, `eval`, command substitutions and git aliases, and also from the raw text, so a merge fed to a shell as text is still seen (a merge word directly followed by `;`, `&` or `|`, and a global flag before `pr`, are read too). It SHALL answer `ask`, and no more than that, when: the command word, the `pr` word or the word in the merge position holds an unresolved expansion (a command word that is a path ending in a literal name other than `gh` is not one); a command substitution is the command word (a substitution followed by `/` and a name other than `gh` is not); `eval` or a shell `-c` is given text with an expansion; `gh` names a user alias from the gh config (`gh dash` or another extension, `--help` and `--version` are not asks); `gh` is given no subcommand word; `gh` is run behind a wrapper the scan cannot read (commands such as `cd`, `mkdir`, `rm`, `brew` that only name gh as an argument are not wrappers, and `command -v gh` runs nothing); a shell (`bash`, `sh`, `zsh`, `dash`, `ksh`, `ash`, `csh`, `tcsh`, `fish`, `busybox sh`) reads commands from stdin (no script file, `-s`, `-`, `/dev/stdin`, or `source` of a `/dev` or `/proc` path); or the words cannot be parsed. A command word that is `gh` in any letter case is read as `gh`. A raw-text match that no word-level merge explains asks `one gh pr merge per command`. It SHALL answer `allow` only when the command holds exactly one `gh pr merge`, resolves to one PR (a literal number, or a branch or URL it can resolve with `gh pr view`), reads the repo from `-R` or `--repo` or from the single `cd` before the merge (a `pushd`, or several `cd`, without `-R` is `ask`), the PR carries the `REVIEWED` label, and the latest run of each check name has finished without failure (`FAILURE`, `CANCELLED`, `TIMED_OUT`, `STARTUP_FAILURE`, `ERROR`, `ACTION_REQUIRED`) and without pending. In every other case it SHALL answer `ask` with the reason, including when the PR has no checks at all or `gh` or `jq` fails.

#### Scenario: Reviewed and green
- **WHEN** the command is `gh pr merge 5 -R o/r --squash` and PR 5 has the `REVIEWED` label and one successful check
- **THEN** the answer is `allow` with the reason `PR #5 REVIEWED + CI green`

#### Scenario: Not reviewed, red, pending or no checks
- **WHEN** PR 5 lacks the label, or has a failing check, or has a pending check, or has no checks
- **THEN** the answer is `ask` with the matching reason (`lacks REVIEWED label`, `failing check(s)`, `pending check(s); wait for CI`, `no CI checks`)

#### Scenario: Superseded cancelled run
- **WHEN** a check name has an earlier `CANCELLED` run and a later `SUCCESS` run
- **THEN** only the later run counts and the gate can allow

#### Scenario: Chained or directory-changing merge
- **WHEN** the command is `gh pr merge 5 && gh pr merge 6`, or `cd ../other && gh pr merge 5` with no `-R`
- **THEN** the answer is `ask` for the first, and for the second the repo is read from the `cd` target

#### Scenario: Not a merge
- **WHEN** the command is `gh pr view 5`
- **THEN** the hook makes no decision

#### Scenario: Quoting or expansion hides the merge
- **WHEN** the command is `gh pr "merge" 5`, `gh pr m''erge 5`, `gh pr mer\ge 5`, `"gh" pr merge 5` or `g''h pr merge 5` and PR 5 lacks `REVIEWED`
- **THEN** the answer is `ask` with `lacks REVIEWED label`, as for the plain command

#### Scenario: No settings filter, quick exit
- **WHEN** `claude/settings.example.json` wires `gate-self-merge`
- **THEN** the entry carries no `if`, and the hook exits with no decision before any python or jq only when the raw input has no `gh` in any letter case, no backslash escape other than `\n`, `\t` and `\r` (each read as a separator), and none of a quote, `$`, backtick, glob character, brace, `<(`, `/dev/`, `/proc/`, `stdin`, `eval` or shell word

#### Scenario: Shell reads a heredoc
- **WHEN** the command is `bash <<EOF` with a pinned `gh pr merge` in the body
- **THEN** the answer is `ask` because a shell reads commands from stdin

#### Scenario: Unresolved word in the merge position
- **WHEN** the command is `m=merge; gh pr $m 5` or `gh pr $(echo merge) 5`
- **THEN** the answer is `ask` and `gh` is not called
