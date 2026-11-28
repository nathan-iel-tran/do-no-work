## Context
CLAUDE.md says to implement in a worktree and never in the primary checkout, and allows a trivial single-file edit in a shared checkout. Past incidents all share a shape: a primary checkout (git-dir equals git-common-dir) got mutated by an agent, or an agent worktree was cut from a stale primary.

## Decisions
- **Primary checkout test.** `git rev-parse --path-format=absolute --git-dir --git-common-dir --show-toplevel` in one call. Equal dirs means primary. Linked worktrees (including `.claude/worktrees/agent-*`) differ, so they can never trigger; this is what keeps the guard lenient.
- **Scope.** Only repos whose top level is under `~/Github`, and not listed in `push-main-allow.txt` next to the hook (the same file `push-guard.py` reads). Everything else exits before any git call.
- **Ask, not deny, for edits and git mutations.** The trivial-edit allowance in CLAUDE.md makes a prompt the honest answer; the owner approves the one-file case.
- **Only tracked files.** A new untracked file cannot clobber anything. A path that does not exist, or lies outside a repo, is allowed.
- **Dirty means tracked changes.** `git status --porcelain --untracked-files=no`. It is faster and untracked files are not what `checkout`, `reset` or `commit` overwrite. A clean primary checkout can be switched freely.
- **Bash detection.** Cheap substring prefilter, then the command is normalised with `push-guard.py --strip` (so heredoc bodies and quoted text do not match) and matched against `git [-C dir] [-c k=v] <subcommand>` at the start of a command segment. `git stash list|show` is read-only and not matched. A `git -C <dir>` names the repo; otherwise the session cwd does. `cd` is not followed: a miss is lenient, a false positive is a bug.
- **Agent check.** Runs only for `isolation: "worktree"`, in the session cwd's primary checkout. Off the default branch denies without touching the network. Otherwise `git fetch -q origin` killed after 8 seconds by a background timer (no `timeout` binary needed, since macOS lacks one), then `HEAD..origin/<default>` greater than zero denies. A failed fetch (offline) skips the behind check and allows. The default branch is `origin/HEAD`, else `origin/main`, else `origin/master`; none found allows.
- **Fix commands in the reason.** Off branch: `git -C <repo> fetch && git -C <repo> switch <default>`. Behind: `git -C <repo> pull --ff-only`.
- **Silent allow.** No output and exit 0, so the hook adds no opinion and other guards and permission rules still apply. No `onFailure: block`: a crash must not wedge editing.

## Risks
- Prompt fatigue if the primary-checkout rule fires on legitimate quick edits. Mitigated by tracked-only, allowlist and ask rather than deny.
- Stale `origin/<default>` when the fetch fails: accepted, the check is advisory offline.
