## Why

fix-143: the merge gate and the push guard decide from the text of a Bash command, before it runs. #318 (push guard) was BLOCKed five times and #321 (self-merge guard) three times this week, each round on a new spelling of the same push or merge: quoting, a pipe into a shell, `xargs`, `env`, an alias, a variable. A text parser has to model the shell; the program that is finally run does not.

## What Changes

- New `guard/gh`, a wrapper the installer puts ahead of the real `gh` on `PATH`. It sees the real argument list, so quoting, pipes and wrappers no longer matter. Outside a Claude Code session, and for every command that is not a merge, it replaces itself with the real `gh`. A `gh pr merge` runs only in one written form (`gh pr merge <number>` with `--match-head-commit` and a short list of other whole arguments), with the pin equal to the live head, the `REVIEWED` label and green checks, never with `--admin` or `--auto`, and never when the dial is `less`. The wrapper does not imitate gh's parser: a flag before the command, any other merge spelling, a `gh api` call that writes in any but one accepted form or names a merge route, a GraphQL document that is not plainly a query, and a gh alias it cannot show harmless are refused with the command to use instead.
- New `guard/pre-push`, run by git itself with the refs it is about to send. In a Claude Code session it refuses an update or delete of `main` or `master` on any remote, except a fast-forward to a repository the owner lists in `~/.claude/hooks/direct-main-repos`, and refuses every push when the dial is `less`. It then runs the hook it replaced.
- `install.sh` places both, adds the wrapper directory to `PATH` in the shell rc, and gains `--guard-repos DIR`, `--unguard-repos DIR` and `--remove-action-guard`.
- `install.sh` installs `@fission-ai/openspec` at 1.7.0, the version CI validates with, instead of the latest: an unpinned install moved a machine to a release whose strict validation rejects the current specs.
- The text guards (`autonomy-gate`, `push-guard.py`, `gate-self-merge`) are unchanged and stay the first line.

## Non-goals

- Closing the gap for an agent that sets out to avoid the guard. See `design.md`: only a GitHub ruleset does that.
- Who applied `REVIEWED`: `gate-self-merge` keeps that check.
- A `dnw-doctor` check and a redrawn install diagram (other files; follow-ups in `tasks.md`).

## Impact

- Guard paths: new files under `guard/`; no existing hook, deny rule or settings file changes.
- Specs: `agent-guardrails` (new requirements for the wrapper and the hook), `installer` (new requirements for the action guard; `Dependencies and upstream skills` modified for the OpenSpec pin).
- Code: `guard/gh`, `guard/pre-push`, `install.sh`, `tests/action_guard_gh_test.sh`, `tests/action_guard_push_test.sh`, `tests/action_guard_install_test.sh`, `docs/hooks.md`, `docs/REFERENCE.md`, `docs/install.md`, `docs/scripts.md`, `README.md`, `changelog.d/fix-143.md`.
