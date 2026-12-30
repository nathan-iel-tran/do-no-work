## ADDED Requirements

### Requirement: Push guard fails closed on unresolved expansions
`push-guard` SHALL answer `ask` when the subcommand word of a `git` command, or either of the first two words after `gh`, holds a `$`, a backtick, a brace, or a glob character, or is followed directly by a command substitution; it SHALL NOT evaluate variables. A `cd`, `pushd` or `popd` whose target holds an expansion or glob, is `-` or is missing after `popd`, and a `git -C` with such a target, SHALL mark the working directory unknown; a push after it that has no refspec, or whose refspec is `HEAD` or `@`, SHALL answer `ask`.

The push configuration given with `git -c`, `--config-env`, `GIT_CONFIG_COUNT` with `GIT_CONFIG_KEY_<n>` and `GIT_CONFIG_VALUE_<n>`, `GIT_CONFIG_PARAMETERS`, or an earlier `export`, `declare -x` or `typeset -x` of these, or an assignment of them after `set -a` or `set -o allexport` or to a name already exported, SHALL apply to the push check: the keys `push.*`, `remote.*.push`, `remote.pushDefault`, `branch.*.pushRemote`, `branch.*.merge` and `branch.*.remote` are passed to the resolution of the push target, a `remote.*.push` value is checked as a refspec, and a value that cannot be read answers `ask`. `GIT_CONFIG_GLOBAL`, `GIT_CONFIG_SYSTEM` or `GIT_CONFIG` on a push SHALL answer `ask`.

`git send-pack`, `git http-push` and `git subtree push` SHALL be treated as pushes: their refspecs are checked like `git push` refspecs, a `send-pack` without a refspec or with `--stdin` answers `ask`, and with `--less` each is reported as a push. These answers SHALL replace the clause "SHALL make no decision on other commands" of the requirement "Push and merge block in less mode" for the commands named here, at either dial level. The fast path of `autonomy-gate` SHALL send `send-pack`, and a `git` or `gh` word followed in the same segment by `$`, a backtick or `{`, to the parser. The shell fast path SHALL decode the JSON string escapes of the command (`\\`, `\"`, `\n`, `\t`, `\r`, `\b`, `\f`) before it looks for keywords, each escape once and an escaped backslash first, and SHALL send a command holding any other escape or a raw control character to the parser; it SHALL then apply the same rule as the Python fast path (drop a backslash-newline, then every quote and backslash, match the keywords without regard to ASCII case), so no command that the Python fast path sends to the parser ends in the shell fast path.

#### Scenario: Expansion in the subcommand word
- **WHEN** the command is `a=pu; git ${a}sh origin HEAD:main`, `git $(printf pu)sh origin HEAD:main`, `gh pr $m 5` or `gh $(echo pr) merge 5`
- **THEN** the answer is `ask`

#### Scenario: Unknown working directory
- **WHEN** the session is on a feature branch and the command is `cd $D && git push` or `cd $HOME/../repo2 && git push`
- **THEN** the answer is `ask`
- **AND** `cd "$DIR" && git status` and `cd $D && git push origin feature` get no decision

#### Scenario: Push configuration overrides
- **WHEN** the branch tracks `b/main` and the command is `git -c push.default=upstream push b`, `git -c remote.b.push=HEAD:main push b`, or the same with `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream` as a prefix or an earlier `export`
- **THEN** the answer is `deny` or `ask`

#### Scenario: Backslash inside a keyword
- **WHEN** the command is `git update-\ref refs/heads/main HEAD` or `git commi\t -n -m x`, or `gh pr me\rge 5` with the dial at `less`
- **THEN** the answer is `deny`

#### Scenario: The two fast paths agree
- **WHEN** one table of commands, holding every keyword with a backslash before each of its letters, split by quotes and after a newline, tab and carriage return, is given to `autonomy-gate.sh` and to `autonomy_gate.py` directly
- **THEN** both give the same output for every command, and a command with no keyword gets no decision without a Python process

#### Scenario: Push plumbing
- **WHEN** the command is `git send-pack origin HEAD:main` or `git subtree push --prefix=x origin main`
- **THEN** the answer is `deny`
- **AND** with the dial at `less`, `git send-pack origin feature` is denied as a push
