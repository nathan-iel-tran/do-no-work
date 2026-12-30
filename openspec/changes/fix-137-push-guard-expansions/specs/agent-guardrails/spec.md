## ADDED Requirements

### Requirement: Push guard fails closed on unresolved expansions
`push-guard` SHALL answer `ask` when the subcommand word of a `git` command, or either of the first two words after `gh`, holds a `$`, a backtick, a brace, or a glob character, or is followed directly by a command substitution; it SHALL NOT evaluate variables. A `cd`, `pushd` or `popd` whose target holds an expansion or glob, is `-` or is missing after `popd`, and a `git -C` with such a target, SHALL mark the working directory unknown; a push after it that has no refspec, or whose refspec is `HEAD` or `@`, SHALL answer `ask`.

The push configuration given with `git -c`, `--config-env`, `GIT_CONFIG_COUNT` with `GIT_CONFIG_KEY_<n>` and `GIT_CONFIG_VALUE_<n>`, `GIT_CONFIG_PARAMETERS`, or an earlier `export` of these SHALL apply to the push check: the keys `push.*`, `remote.*.push`, `remote.pushDefault`, `branch.*.pushRemote`, `branch.*.merge` and `branch.*.remote` are passed to the resolution of the push target, a `remote.*.push` value is checked as a refspec, and a value that cannot be read answers `ask`. `GIT_CONFIG_GLOBAL`, `GIT_CONFIG_SYSTEM` or `GIT_CONFIG` on a push SHALL answer `ask`.

`git send-pack`, `git http-push` and `git subtree push` SHALL be treated as pushes: their refspecs are checked like `git push` refspecs, a `send-pack` without a refspec or with `--stdin` answers `ask`, and with `--less` each is reported as a push. These answers SHALL replace the clause "SHALL make no decision on other commands" of the requirement "Push and merge block in less mode" for the commands named here, at either dial level. The fast path of `autonomy-gate` SHALL send `send-pack`, and a `git` or `gh` word followed in the same segment by `$`, a backtick or `{`, to the parser.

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

#### Scenario: Push plumbing
- **WHEN** the command is `git send-pack origin HEAD:main` or `git subtree push --prefix=x origin main`
- **THEN** the answer is `deny`
- **AND** with the dial at `less`, `git send-pack origin feature` is denied as a push
