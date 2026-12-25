## Flow

`launch` in `bin/team-dispatch` runs, in this order: the sandbox decision, `eng_app_token` (new), the worktree, the settings, the spawn. A failure of `eng_app_token` is `conclude blocked` before anything is created, the same shape as "no sandbox".

`eng_app_token <repo>` (dispatcher) calls `team_app_token <repo>` (`bin/team-lib.sh`), which:

1. Runs `eng_app_id_command` and `eng_app_key_command` with `bash -c`, standard input closed, standard error discarded, each bounded to 30 seconds through `run_bounded`. The output is captured through a pipe (`run_bounded` writes to `/dev/stdout` inside a command substitution), never a file: the scratch directory is mode 0700 but the engineer runs as the same user and the sandbox does not hide `/tmp`, so a file there, however short-lived, is readable by an engineer from an earlier tick. The ID must match `^[A-Za-z0-9]+$`, the key must hold a PEM private-key header line.
2. Builds `base64url(header).base64url(payload)` with `iat` 60 seconds back, `exp` 540 seconds ahead, `iss` the App ID, and signs it with `printf '%s\n' "$key" | openssl dgst -sha256 -sign /dev/stdin -binary <file>`: the key never reaches an argument list or a file, and the data file holds no secret.
3. `GET /repos/<repo>/installation`, then `POST /app/installations/<id>/access_tokens` with the body `{"repositories":["<name>"],"permissions":{"contents":"write","pull_requests":"write","issues":"write"}}`. Both go through `curl`; the JWT is sent through `-K -` (a config on standard input), not as an argument, so `ps` never shows it, and the answer comes back on standard output (`-w '\n%{http_code}'`), never `-o <file>`, so the token is never on disk. The bodies are handed to `jq` through `printf | jq`, not a here-string, which bash 3.2 writes to a temporary file.
4. Accepts the answer only when it holds a non-empty `token`, its `repositories` are exactly the one requested name (case-insensitive) and its `permissions` hold only `contents`, `pull_requests`, `issues` and `metadata` at no higher level than asked. A token wider than requested would defeat the whole change, so the dispatcher checks the answer instead of trusting that GitHub honoured the request.

The token is held in `ENG_TOKEN` until `spawn_run` has built the environment, then cleared. `spawn_run` removes any `GH_TOKEN`, `GITHUB_TOKEN` and `GH_CONFIG_DIR` that `eng_env` passed and appends the token twice plus `GH_CONFIG_DIR=<cache>/gh`. The owner's own `GH_TOKEN` in the dispatcher's environment never reaches the run: the environment is an allowlist, and the added names replace anything on it.

## Why `gh` and `git` keep working

`gh` uses `GH_TOKEN` before any config file. `git push` over https uses the host's `credential.helper` (`gh auth git-credential`, set in the owner's `~/.gitconfig`), and that helper answers with `GH_TOKEN`. `~/.config/git` stays readable. `GH_CONFIG_DIR` points at a per-run directory inside the writable cache, because a denied read of `~/.config/gh` is an error, not an absent file, on a Seatbelt host and `gh` would stop on it.

## Where the secrets live

The dispatcher already takes its secrets from its login-shell environment and its own files, never from `config.json` or a repo (`CLAUDE_CODE_OAUTH_TOKEN`, the `gh` login). The App ID and key follow that: `config.json` holds only the commands that fetch them, so the file can sit in the private config repo. The default commands read two files under `$HOME/.config/do-no-work/engineer-app/`, outside the config repo. The path is `$HOME/.config` and not `$XDG_CONFIG_HOME`: the sandbox hides `~/.config` and nothing else, so a default that followed `XDG_CONFIG_HOME` could land in a directory the engineer can read. A custom command is the owner's to keep under a hidden path; the docs say so. `eng_sandbox_allow_read` refuses `~/.config`, `~/.config/gh` and anything under `gh`, so a grant cannot reopen the login. An owner who keeps the key in `pass` sets `eng_app_key_command` to `pass show <entry>`: a command that needs a prompt fails inside 30 seconds and the run is `blocked` with `eng_app_key_command failed` or `timed out`.

## Failures

Each ends the run `blocked`, `needs-human`, no worktree. The reason is posted on the issue, so it names the cause and never the command, its output, the key or a response body.

| Cause | Reason |
|---|---|
| a command fails, times out or prints nothing | `the engineer GitHub App is not configured: eng_app_id_command failed (exit 1)` |
| ID not alphanumeric, key not a PEM | `... eng_app_key_command did not print a private key` |
| `openssl`, `curl` or `perl` missing | `... openssl is not installed` |
| signing fails | `... cannot sign the App JWT` |
| installation lookup 404 | `... the App is not installed on <repo>` |
| 401 | `... GitHub rejected the App JWT (check the App ID and key)` |
| other HTTP status, no token, wider answer | `... GitHub answered HTTP <code>` / `... returned a token that is not scoped to <repo>` |

The detail beyond the reason goes to the dispatcher's own log (standard error), still without secrets.

## Alternatives

- A fine-grained personal access token per repo: cannot be minted by a script, no expiry control, owner-bound.
- `gh auth token` from the owner's login: the thing being removed.
- Minting inside the sandbox: puts the key in the sandbox.
- A cached token across runs: a longer-lived credential in a file for no gain; minting costs two HTTP calls.

## Known limits

- One hour lifetime against `max_run_minutes` 90.
- `gh pr checks` reads check runs and statuses, which the three permissions do not cover; it may report nothing. The owner chose the three; adding `checks: read` and `statuses: read` is a one-line change in `team_app_token` if the engineer needs them.
- `allow_unsandboxed_checks` hosts: see Non-goals.
