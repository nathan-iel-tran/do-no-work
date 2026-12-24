## ADDED Requirements

### Requirement: Engineer GitHub token
Before an engineer run starts or resumes, `team-dispatch` SHALL mint a GitHub App installation token for the run's one target repo and SHALL give the run no other GitHub credential. It SHALL read the App ID and the App private key by running the owner config commands `eng_app_id_command` and `eng_app_key_command` with `bash -c` (standard input closed, standard error discarded, each bounded to 30 seconds), whose defaults print `app-id` and `private-key.pem` from `$HOME/.config/do-no-work/engineer-app/`. The commands' output, and GitHub's answers, SHALL be read through pipes and never from a file. It SHALL sign an RS256 App JWT with `openssl`, the key going to `openssl` through standard input only, look up the installation with `GET /repos/<repo>/installation`, and request the token with `POST /app/installations/<id>/access_tokens` whose body names exactly the target repo in `repositories` and `contents`, `pull_requests` and `issues` at `write` in `permissions`, and nothing else. It SHALL accept the answer only when it holds a token, lists exactly that repo and grants no permission beyond those three and `metadata: read`. It SHALL set the token as `GH_TOKEN` and `GITHUB_TOKEN` in the run's environment, replacing any value `eng_env` passed, and `GH_CONFIG_DIR` to an empty per-run directory. The generated sandbox settings SHALL NOT allow reading `~/.config/gh` and SHALL deny the Read tool `~/.config/gh/**`, and the config SHALL refuse an `eng_sandbox_allow_read` entry that reopens it. The key and the signed JWT SHALL appear in no argument list, file, log, run record, settings file, result file, issue comment or status feed, and the token SHALL appear only in the run's environment (passed through `env -i`, as the other credentials already are). When the ID or key cannot be read, the App is not installed on the repo, or the answer is wider than asked, the dispatcher SHALL NOT fall back to any other credential: it SHALL record the run `blocked` before a worktree is made, add `needs-human`, and comment a reason that names the cause and never a command, its output or a response body.

#### Scenario: Token scoped to the one repo
- **WHEN** an engineer starts for `o/app#1` with the App configured
- **THEN** the installation lookup is for `o/app`, the token request body is `{"repositories":["app"],"permissions":{"contents":"write","pull_requests":"write","issues":"write"}}`, both requests carry a JWT whose signature verifies against the App's public key with `iss` the App ID and a lifetime of at most 10 minutes, and the engineer's `GH_TOKEN` and `GITHUB_TOKEN` are the token the request returned

#### Scenario: Owner login not reachable
- **WHEN** the per-run settings are written for a sandboxed engineer and `~/.config/gh` exists
- **THEN** `sandbox.filesystem.allowRead` does not hold `~/.config/gh`, `denyRead` holds `~/.config`, the Read deny list holds `Read(~/.config/gh/**)` and the run's `GH_CONFIG_DIR` is a directory under the run's cache

#### Scenario: Grant that would reopen the login
- **WHEN** `eng_sandbox_allow_read` holds `~/.config`, `~/.config/gh` or a path under it
- **THEN** the config is refused with `team: config: eng_sandbox_allow_read must not grant ~/.config/gh or a directory that holds it`

#### Scenario: No secret file
- **WHEN** a run is launched
- **THEN** no file under the dispatcher's scratch directory holds the key at any moment, and none is named `app-secret` or `app-response.json`

#### Scenario: Dispatcher token in the environment
- **WHEN** the dispatcher's own environment holds `GH_TOKEN` and `eng_env` lists `GH_TOKEN`
- **THEN** the engineer's `GH_TOKEN` is the minted token, not the dispatcher's

#### Scenario: App not configured
- **WHEN** the App ID or key command fails, times out or prints something that is not an ID or a private key
- **THEN** no engineer starts and no worktree is made, the record is `blocked` with a reason starting `the engineer GitHub App is not configured`, `needs-human` is added, `claimed:eng` is removed, and no token request was sent

#### Scenario: App not installed on the repo
- **WHEN** the installation lookup answers 404
- **THEN** the record is `blocked` with a reason that says the App is not installed on that repo, and no token was requested

#### Scenario: Answer wider than asked
- **WHEN** the token answer lists a second repo or a permission beyond the three
- **THEN** the record is `blocked`, the engineer does not start and the token is not used

#### Scenario: No secret in a log
- **WHEN** a run finishes, or a run is blocked because the key command failed after printing the key on standard error
- **THEN** no byte of the key, no signed JWT and no token appears in the dispatcher's output, the run log, the run record, the settings file, the result files, the `claude` arguments or any issue comment, and the key appears in no environment at all

#### Scenario: A resume mints its own token
- **WHEN** a handed-off run resumes
- **THEN** a new token is requested and the resumed run holds that one
