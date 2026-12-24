## Why

fix-64: a security review on 25 Dec 2026 (finding H1) found that the engineer sandbox re-grants read of `~/.config/gh` (`ENG_ALLOW_READ` in `bin/team-dispatch`), which holds the owner's GitHub tokens with `repo`, `workflow`, `admin:org` and `delete_repo`. `Bash(bash tests/*)`, `npm`, `go` and `make` are allowed, and a script they run is not seen by the `gh` deny rules, so one prompt injection in an issue could merge a PR, apply `REVIEWED`, push the private team config or send the token out. Engineer runs are currently stopped by a missing `socat`; this has to land before it is installed.

## What Changes

- **A token per run** (`bin/team-lib.sh`, `bin/team-dispatch`): before a run starts or resumes, the dispatcher mints a GitHub App installation token for the one target repo with `contents`, `pull_requests` and `issues` write and nothing else. It reads the App ID and private key by running two owner config commands, signs the App JWT with `openssl` (key on standard input), finds the repo's installation, requests the token with `repositories` set to that repo, checks the answer is scoped to it, and passes the token to the run as `GH_TOKEN` and `GITHUB_TOKEN`. `GH_CONFIG_DIR` points at an empty per-run directory, so `gh` never reads a config file under the real home.
- **No owner credential in the sandbox** (`bin/team-dispatch`): `~/.config/gh` is no longer reopened for the engineer. It is hidden like every other credential directory, for Bash (`denyRead`) and for the Read tool (a `Read(~/.config/gh/**)` deny rule).
- **Refuse, never fall back** (`bin/team-dispatch`): when the App ID or key cannot be read, the App is not installed on the repo, or GitHub's answer is wider than asked, the run is `blocked` before a worktree is made, with a reason that names the cause and never the command, its output or any secret. Nothing falls back to the owner's `gh` login.
- **Config** (`bin/team-lib.sh`, `examples/team/config.json`, `docs/config.md`, `docs/team.md`): two owner keys, `eng_app_id_command` and `eng_app_key_command`, each a command whose output is the value. The defaults read `app-id` and `private-key.pem` from `$HOME/.config/do-no-work/engineer-app/`, a directory the sandbox hides; an owner who keeps them in a password manager sets a command for it. `eng_sandbox_allow_read` now refuses `~/.config`, `~/.config/gh` and anything under `gh`, so a grant cannot reopen the login.

## Non-goals

- No change to who may apply `REVIEWED`, to `gate-self-merge` or to any guard hook. `issues: write` still lets a token label an issue; the merge gate checking who applied `REVIEWED` is a separate change.
- No change to the other headless roles (chief, librarian, miner, security, mechanic). They run `gh` as the owner on the host, outside any engineer sandbox.
- No change for a host that sets `allow_unsandboxed_checks`: an unsandboxed engineer runs as the owner and can still read `~/.config/gh` by path. The token narrows what the engineer's own `gh` and `git` use; only the sandbox hides the file.
- No `checks`, `statuses`, `actions` or `workflows` permission. The owner chose the three.
- The dispatcher does not create or install the App.

## Impact

- Spec: software-team (added requirement, "Engineer GitHub token").
- Guard files: `bin/team-dispatch` and `bin/team-lib.sh` are in the `dnw-apply` alert list. No guard hook and no `claude/settings.example.json` deny rule changes. The per-run `DENY_RULES` are unchanged; the generated Read deny list gains `Read(~/.config/gh/**)`.
- What an unattended engineer can do afterwards that it could not before: less. It no longer reaches the owner's GitHub login. It holds a one-hour token for one repo that can write contents, pull requests and issues there.
- Already-installed machines: `dnw-apply` installs the code, but engineer runs stay `blocked` until the owner creates the GitHub App, installs it on every account the team works in, stores the ID and key where the two commands read them, and, if they use a password manager, sets the two commands in `config.json`.
- A token lives one hour, GitHub's fixed lifetime. A run that goes past it loses `gh` and `git push` access; a handoff or answer resume mints a new one. `max_run_minutes` defaults to 90.
- Installers: only `bin/`, `examples/` and docs change, all in the managed set; neither installer changes.
