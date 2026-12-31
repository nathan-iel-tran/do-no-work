## Context

The existing guards read a command string and answer before the command runs. Every shell feature between the string and the program (quoting, expansion, pipes, `xargs`, `env`, aliases) is something the guard has to model, and each review of #318 and #321 found one it did not. This change checks at the two places where the action is already concrete: the argument list `gh` receives, and the ref list git hands to `pre-push`.

## Decisions

### The wrapper checks arguments, not text
`guard/gh` is found through `PATH`, so a `gh` started by `sh -c`, `xargs`, `env`, `command`, a gh shell alias or a pipe into a shell reaches it with the final arguments. The first version then repeated gh's own rules for finding the command behind flags and for reading `gh pr merge` flags. Review showed that an imitation of gh's parser has the same weakness as a parser of shell text: every form gh accepts and the imitation reads differently is a way through. So the wrapper does not imitate gh. It accepts one written form and refuses the rest:

- The command is read from the first two arguments only. A flag or an empty argument before the command, or between `pr` and its subcommand, is refused when anything follows it, instead of being interpreted.
- `gh pr merge` is accepted only as `gh pr merge <number>` plus whole arguments from a short closed list (`--squash`, `--merge`, `--rebase`, `--delete-branch`, `-R`/`--repo <value>`, `--match-head-commit <value>`). Each of those means the same to gh whatever surrounds it. `--flag=value`, clustered short flags, `--`, `--help` and every other flag are refused with the accepted form in the message, so the wrapper never passes on arguments it might have read differently from gh.
- Everything else must be shown harmless. A list of long-standing command pairs (`pr view`, `issue list`, ...) passes at once: gh does not let an alias take the name of an existing command, so such a pair is the built-in command. For any other command the wrapper reads `gh alias list` and refuses when an alias named by the first argument, or nested under it, could be anything but a listed pair: a `$` placeholder, a shell alias, an alias of an alias, a block expansion or an unlisted target is refused, not expanded. An alias name it cannot read as one or two plain words stops every unlisted command until it is removed. With no such alias, an unlisted command is a built-in other than `pr merge` and `api`, or an extension, and passes.
- `gh api`: an allowlist that fails closed, the same idea as the merge form. Three earlier versions searched the arguments and bodies for merge routes and mutation names, decoding as they went, and each review found an input the search read differently from gh. So the wrapper no longer searches or decodes anything. A call with nothing that is or begins a method, field or input flag is a read and passes. Every other call must be in the one form the wrapper reads in full: a closed list of whole flags, each value-taking flag taking the next argument as gh does, and exactly one endpoint made of plain path segments. With no query, encoding, host, placeholder, empty or dot segment, the endpoint string is the route, so three exact routes are refused and nothing else needs a pattern. Field values and bodies are data for a REST call, so they are not read and stdin is never touched. A GraphQL call is the one case where a field is the request: its document must be given once as a raw `query=` field, start with `query` or `{`, and hold neither `mutation` nor `subscription`. The list of allowed mutations is empty because this repository's commands send none; a document in a file, on stdin or in a typed field is refused, not read. The form was built from every `gh api` call in this repository's `bin/`, skills, hooks and scripts, and each shape has a passing test. The cost is that some harmless calls must be respelled (a flag joined to its value, a full URL or a query string on a write, a GraphQL document in a file).

The price is that some harmless spellings are refused: `gh pr -R o/r view 5`, an alias for a command with no subcommand, `gh pr merge --help`. The message names what to type instead.

### Pass-through is `exec`
Anything let through, and an allowed merge, ends in `exec` of the real `gh` with the original arguments. There is no child process, so stdin, stdout, stderr, the terminal, signals and the exit code are gh's own. That holds for `gh api` too: the wrapper never reads stdin or a body file. A listed pair costs one bash start; an unlisted command costs one `gh alias list` more.

### The real gh
The first `gh` on `PATH` that does not carry the wrapper's marker line. The wrapper itself carries it, so it skips itself, and two installed copies skip each other instead of looping.

### Checks and the `claude-review` routing red
The wrapper reads the same `statusCheckRollup` as `gate-self-merge` and `land.sh` and judges every reported row. A row that has not completed blocks. A completed row that is not `success`, `neutral` or `skipped` blocks unless a completed `success` of the same workflow and check name has a higher Actions run id, which is `land.sh`'s rule for a rerun. A later `skipped` or `neutral` run therefore never hides a failure, and neither does a check of the same name in another workflow. It counts every reported check, which is stricter than "required", and it leaves out `land.sh`'s two extra allowances for cancelled runs, so it is never looser than `land.sh`.

`land.sh` treats a failed `claude-review / review` as routing, not failure, when its failure annotations are only the `needs-human` routing message and an independent review covers the head. `land.sh` cannot be sourced (it dispatches on its arguments at load) and has no subcommand for this, so reuse without editing it was not possible. The wrapper carries the same `ROUTING_CODES` and annotation filter, and `tests/action_guard_gh_test.sh` fails when either differs from `land.sh`.

One difference remains. `land.sh` accepts two proofs that a review covers the head: an `independent-review` status, or a verdict file given with `--verdict`. The wrapper cannot see a verdict file, so it accepts only the status. Where `land.sh` printed `READY` on a verdict file alone, the merge is refused until `review-pass` has recorded the status. Follow-up: give `land.sh` a subcommand both can call, and have it record the status in that path.

### The hook is per repository, with a shim
git 2.53 has no additive global hook. Config-defined hooks (`hook.<name>.command`) are documented on git's main branch and absent from the 2.53 manual. The alternatives:

| Option | Covers | Cost |
|---|---|---|
| Global `core.hooksPath` with a dispatcher for every hook name | every repository | changes git for the owner's own terminal too: `pre-commit install` refuses to run while it is set, and every hook of every git command goes through a dispatcher |
| Config-defined hooks | every repository | needs a git newer than 2.53 on every machine; an older git ignores the key silently |
| A shim in each repository's hooks directory (chosen) | enrolled repositories | a new clone is unguarded until `install.sh --guard-repos` runs again |

The shim is a few lines and holds no logic: it runs `~/.local/share/do-no-work/guard/pre-push` when present and otherwise the chained hook. An existing `pre-push` is moved to `pre-push.dnw-chained` and run after the guard with the same arguments and stdin; when `pre-commit` later installs its own `pre-push` it moves the shim to `pre-push.legacy` and runs it first, and the shim still finds the chained hook beside it. A `pre-push` that `pre-commit` generated is never chained, because a later `pre-commit install` would make it run itself: it stays, and the shim takes the `pre-push.legacy` place that hook already runs (a hook found there is chained). A repository whose hooks path is outside its own git directory (`core.hooksPath`: a tracked directory, or a global one shared by every repository) is skipped with a message, so a global hook is neither replaced nor chained and those repositories are not covered. Worktrees share the common hooks directory, so enrolling a repository covers them.

Move to config-defined hooks once every machine has a git that supports them.

### Active only in a Claude Code session
Claude Code sets `CLAUDECODE=1` in the shells it starts (verified in a session: `env` shows it). Without it the wrapper is one `exec` and the hook only runs the chained hook, so the owner's terminal behaves as before.

### Direct pushes to `main`
`~/.claude/hooks/direct-main-repos` lists remote URLs, one per line. The hook compares its second argument, the URL git is really pushing to, after dropping the scheme, the user part in front of the host, a trailing `.git` and turning the scp-form colon into a slash. A refusal prints that normalised form, so a token in the URL is not shown. Only a fast-forward or the creation of the branch is exempt; a delete or a rewrite is refused there too. The file lives under `~/.claude/hooks/` because the tamper guard already denies Bash writes there. It is the owner's and is not installed.

## Limits

Stated plainly, without a recipe:

- Both parts trust their environment. They run only where the session's own lookup of `gh` and git's own hook run lead to them, and only while the process can tell it is in a session. An agent that sets out to go around the wrapper or to have git skip its hooks is not stopped by this change. The text guards catch the literal forms of that; nothing that runs on the same machine as the agent catches all of them.
- The hook exists only in enrolled repositories and only when git uses that hooks directory; a repository under `core.hooksPath` cannot be enrolled.
- The wrapper checks merges. Any other write to a branch through the GitHub API, with `gh api` or without, is not checked, and the hook never sees it.
- A gh extension or any other program that talks to the GitHub API itself never passes through the wrapper.
- The wrapper checks that `REVIEWED` is present, not who applied it.
- Only a GitHub ruleset or branch protection on the default branch closes these, because it is enforced on the server.

### Tests never reach a real installer
The mutation run of the first version dropped the `exit` after `--remove-action-guard`, and the installer went on to its package steps with the machine's real `npm`. So every `install.sh` call in the action guard tests passes `--no-deps`, runs in a throwaway `HOME` with stand-ins for `npm`, `npx`, `brew`, `uv` and `curl` first on `PATH`, and the suite fails if one of them was called. `install.sh` now also pins `@fission-ai/openspec` to the version CI validates with, so an install cannot move a machine to a release the specs were not checked against.

## Risks

- A gh release that adds a merge flag, or a new `gh pr` subcommand form: the wrapper refuses what it does not list, with a message, until the list is updated. It fails closed.
- A gh command outside the list is treated as a possible alias: one extra `gh alias list` call, then pass-through.
- The accepted merge form is narrower than gh's. A script that merges with another spelling is refused inside a session and has to be changed to the accepted one.
- `PATH` order is set by the shell rc. If something later in the rc puts the real `gh` first, the wrapper is not used; `command -v gh` in a session shows which one is.
