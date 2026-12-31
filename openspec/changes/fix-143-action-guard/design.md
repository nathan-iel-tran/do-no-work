## Context

The existing guards read a command string and answer before the command runs. Every shell feature between the string and the program (quoting, expansion, pipes, `xargs`, `env`, aliases) is something the guard has to model, and each review of #318 and #321 found one it did not. This change checks at the two places where the action is already concrete: the argument list `gh` receives, and the ref list git hands to `pre-push`.

## Decisions

### The wrapper checks arguments, not text
`guard/gh` is found through `PATH`, so a `gh` started by `sh -c`, `xargs`, `env`, `command`, a gh shell alias or a pipe into a shell reaches it with the final arguments. It then needs only gh's own rules:

- Which command runs: gh (cobra) skips flags to find the command word, and treats a flag written without `=` as taking the next argument unless it is one of its own boolean flags. The wrapper repeats that walk for the root and for `pr`, so `gh pr -R o/r merge 5` is a merge and `gh pr comment 5 --body merge` is not. It does not model the boolean flags (`--help`, `--version`): with one of those before the command word gh prints help or its version and merges nothing, whichever way the wrapper reads it. Arguments after `--` are still read as command words, which only over-matches.
- `gh pr merge` flags: gh (pflag) accepts `--flag value`, `--flag=value`, clustered short flags and `--`. The wrapper parses the same forms against the list of `gh pr merge` flags and refuses a flag it does not know, so it never passes on arguments it read differently from gh.
- `gh api`: no flag parsing. Every argument, every body file and stdin when it is the body are searched for the three GraphQL mutation names; JSON bodies are also decoded with `jq` so an escaped name is seen. An endpoint-shaped argument is matched against the two REST merge routes after percent-decoding. This over-matches (a query that only mentions a mutation name is refused), which is the safe side.
- Aliases: when the command word is not a gh core command the wrapper reads `gh alias list`. A shell alias (`!...`) passes: the `gh` it starts comes back through the wrapper. Any other expansion is classified like a typed command, and a merge is refused instead of checked, because the wrapper's expansion is an approximation of gh's.

### Pass-through is `exec`
Anything that is not a merge, and an allowed merge, ends in `exec` of the real `gh` with the original arguments. There is no child process, so stdin, stdout, stderr, the terminal, signals and the exit code are gh's own. The one exception is a `gh api` call whose body is stdin: the wrapper must read it to search it, so it replays it from a temporary file and returns gh's exit code.

### The real gh
The first `gh` on `PATH` that does not carry the wrapper's marker line. The wrapper itself carries it, so it skips itself, and two installed copies skip each other instead of looping.

### Checks and the `claude-review` routing red
The wrapper reads the same `statusCheckRollup` as `gate-self-merge` and `land.sh` and takes the latest run per check name; green is `success`, `neutral` or `skipped`. It counts every reported check, which is stricter than "required".

`land.sh` treats a failed `claude-review / review` as routing, not failure, when its failure annotations are only the `needs-human` routing message and an independent review covers the head. `land.sh` cannot be sourced (it dispatches on its arguments at load) and has no subcommand for this, so reuse without editing it was not possible. The wrapper carries the same `ROUTING_CODES` and annotation filter, and `tests/action_guard_gh_test.sh` fails when either differs from `land.sh`. Follow-up: give `land.sh` a subcommand both can call.

### The hook is per repository, with a shim
git 2.53 has no additive global hook. Config-defined hooks (`hook.<name>.command`) are documented on git's main branch and absent from the 2.53 manual. The alternatives:

| Option | Covers | Cost |
|---|---|---|
| Global `core.hooksPath` with a dispatcher for every hook name | every repository | changes git for the owner's own terminal too: `pre-commit install` refuses to run while it is set, and every hook of every git command goes through a dispatcher |
| Config-defined hooks | every repository | needs a git newer than 2.53 on every machine; an older git ignores the key silently |
| A shim in each repository's hooks directory (chosen) | enrolled repositories | a new clone is unguarded until `install.sh --guard-repos` runs again |

The shim is a few lines and holds no logic: it runs `~/.local/share/do-no-work/guard/pre-push` when present and otherwise the chained hook. An existing `pre-push` is moved to `pre-push.dnw-chained` and run after the guard with the same arguments and stdin; when `pre-commit` later installs its own `pre-push` it moves the shim to `pre-push.legacy` and runs it first, and the shim still finds the chained hook beside it. A repository whose hooks path is inside its work tree (a tracked hooks directory) is skipped with a message. Worktrees share the common hooks directory, so enrolling a repository covers them.

Move to config-defined hooks once every machine has a git that supports them.

### Active only in a Claude Code session
Claude Code sets `CLAUDECODE=1` in the shells it starts (verified in a session: `env` shows it). Without it the wrapper is one `exec` and the hook only runs the chained hook, so the owner's terminal behaves as before.

### Direct pushes to `main`
`~/.claude/hooks/direct-main-repos` lists remote URLs, one per line. The hook compares its second argument, the URL git is really pushing to, after dropping the scheme, user, a trailing `.git` and turning the scp-form colon into a slash. Only a fast-forward or the creation of the branch is exempt; a delete or a rewrite is refused there too. The file lives under `~/.claude/hooks/` because the tamper guard already denies Bash writes there. It is the owner's and is not installed.

## Limits

Stated plainly, without a recipe:

- Both parts trust their environment. They run only where the session's own lookup of `gh` and git's own hook run lead to them, and only while the process can tell it is in a session. An agent that sets out to go around the wrapper or to have git skip its hooks is not stopped by this change. The text guards catch the literal forms of that; nothing that runs on the same machine as the agent catches all of them.
- The hook exists only in enrolled repositories and only when git uses that hooks directory.
- A gh extension or any other program that talks to the GitHub API itself never passes through the wrapper.
- The wrapper checks that `REVIEWED` is present, not who applied it.
- Only a GitHub ruleset or branch protection on the default branch closes these, because it is enforced on the server.

## Risks

- A gh release that adds a merge flag: the wrapper refuses the unknown flag with a message until the list is updated. It fails closed.
- A new gh core command is treated as a possible alias: one extra `gh alias list` call, then pass-through.
- `PATH` order is set by the shell rc. If something later in the rc puts the real `gh` first, the wrapper is not used; `command -v gh` in a session shows which one is.
