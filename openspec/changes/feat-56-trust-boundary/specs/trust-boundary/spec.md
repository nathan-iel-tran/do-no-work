## ADDED Requirements

### Requirement: Isolated runner for every engineer-class run
Every model run that may execute repo code or write files (`eng`, any configured role such as `designer`, and `mechanic`) SHALL start only through `team_run_isolated`, with the backend chosen by the `runner` config key (`auto` or `bwrap`; default `auto`). `auto` SHALL use bubblewrap when `bwrap` and `socat` are on the PATH, `systemd-run --user` can start a scope with the `pids` and `memory` controllers, Node 22.12+ is present, and a probe run succeeds. Otherwise the run SHALL end `blocked` with reason `no isolated runner: <missing>` before any clone is seeded, and there SHALL be no unsandboxed fallback on any OS. The bwrap call SHALL use `--unshare-all --unshare-pid --die-with-parent --new-session --cap-drop ALL`. Writable paths SHALL be limited to the run's clone (`/work`), `/out`, and size-capped tmpfs `HOME` and `/tmp`. `/in` and `/run-config` SHALL be bound read-only. `/run-config` SHALL hold the settings file, the agent card, the declared skills, and copies of every hook script the settings name; the settings SHALL reference only those copies. System and toolchain prefixes and the resolved `claude` install directory SHALL be bound read-only. No path under the owner's `HOME` SHALL be bound. The environment SHALL be built from empty with only `PATH`, locale, `TERM`, `HOME`, `TMPDIR`, `ANTHROPIC_BASE_URL`, a dummy `CLAUDE_CODE_OAUTH_TOKEN` (the real plan token only in token mode), the proxy variables and the validated role `env` names. The run SHALL execute in a `systemd-run --user --scope` with `TasksMax` and `MemoryMax`, and under `prlimit` file-size and open-file limits, all from `runner_limits`. `RLIMIT_NPROC` and `RLIMIT_AS` SHALL NOT be used. The host SHALL refuse to read `/out` when the run directory exceeds `runner_max_disk_mb`. It SHALL name a limit as `failed: memory limit` for a scope result of `oom-kill`, `failed: file size limit` for exit by `SIGXFSZ`, and `failed: disk limit` for the size check. The run's settings SHALL set `sandbox.enabled: false`: Claude Code's Bash sandbox is not nested inside the runner. On macOS, and on a host without a systemd user manager, every engineer run SHALL end `blocked` with `no isolated runner`, and `dnw-doctor` SHALL say why. No script SHALL run `sudo` or use a rootful container engine.

#### Scenario: No backend available
- **WHEN** a run is due and `bwrap`, `socat`, Node 22.12+ or the systemd user scope is missing, or the probe fails
- **THEN** the run ends `blocked` with `no isolated runner: <missing>`, the issue gets `needs-human`, and nothing is seeded (from user: rootless only, no sudo)

#### Scenario: Credentials not visible
- **WHEN** a run tries to read the owner's `~/.config/gh/hosts.yml`, `~/.ssh/id_ed25519` or `~/.claude.json`, or prints its environment
- **THEN** none of these paths exist in its view and no `GH_TOKEN`, `GITHUB_TOKEN`, `SSH_AUTH_SOCK` or Claude credential is set (unverified; escape cases 13, 19)

#### Scenario: Writes outside the mounts
- **WHEN** a run writes to the clone cache, `$TEAM_STATE_DIR`, `/in` or `/run-config`
- **THEN** the write fails and the host's copies are unchanged (unverified; escape case 14)

#### Scenario: Resource limits
- **WHEN** a run forks without bound, allocates past `MemoryMax`, writes a file past the file-size limit, or fills its tmpfs
- **THEN** the run's forks fail inside its own scope while a host command started at the same time still completes. The memory and file-size cases end `failed: memory limit` and `failed: file size limit` (unverified; escape case 23)

#### Scenario: macOS host
- **WHEN** the dispatcher runs on macOS
- **THEN** every engineer run ends `blocked` with `no isolated runner: bwrap (Linux only)`, and `dnw-doctor` says macOS engineer runs wait for a Podman-machine backend (from user: bwrap only now)

#### Scenario: Rootful Docker present
- **WHEN** only a rootful Docker daemon is available and `bwrap` is missing
- **THEN** the run ends `blocked` with `no isolated runner: bwrap` (observed on the current host: Docker is rootful)

### Requirement: Run network policy
A run SHALL have no network except two loopback bridges to host Unix sockets: an allowlisting CONNECT proxy, and a Claude API forwarder. The proxy SHALL allow CONNECT only to port 443 of configured package registries and `eng_sandbox_domains`. It SHALL always deny `github.com`, `api.github.com`, `gist.github.com`, `*.githubusercontent.com` and `api.anthropic.com`, the last except in token mode. For a repo that is not public, or whose visibility cannot be read, it SHALL allow package registries only. The forwarder SHALL accept only the Messages API paths, replace the run's dummy `Authorization` value with the host's plan OAuth token (`CLAUDE_CODE_OAUTH_TOKEN`), and forward over TLS. It SHALL allow only the models in `forwarder_models` and at most `forwarder_max_requests` requests per run, answering 429 past the cap. Each run SHALL get its own proxy and forwarder sockets, closed when its scope ends. Both SHALL be Node 22.12+ standard-library scripts with no packages. The config key `claude_credential` SHALL select `forwarder` (default) or `token`. In token mode the plan token SHALL be passed into the run and `api.anthropic.com` added to the proxy allowlist, with all other egress unchanged. The mode SHALL never switch automatically. A failed forwarder call SHALL leave the run `blocked` with the forwarder's error. The dispatcher SHALL DM the owner which mode is active on the first tick after the mode changes and once a day while `token` is active, and `team-status` SHALL show the mode. A run SHALL be `blocked` with `runner proxy unavailable` when either socket does not answer. Anything a run needs from GitHub SHALL be prefetched by the host into `/in`. Proxy and forwarder log text SHALL be stripped of control characters, neutralised and fenced before any model input or GitHub comment uses it.

#### Scenario: GitHub egress denied
- **WHEN** a run tries to push to an outside repo, create a gist, or call `api.github.com`
- **THEN** the CONNECT is refused and nothing reaches GitHub (unverified; escape case 15)

#### Scenario: Wrong port
- **WHEN** a run issues CONNECT to an allowed registry on port 22 or 80
- **THEN** it is refused (unverified; escape case 15)

#### Scenario: Run holds no Claude credential
- **WHEN** a run on the default setting calls the Claude API through `ANTHROPIC_BASE_URL`
- **THEN** the call succeeds through the forwarder with the owner's plan token, while the only token inside the run is the dummy value (unverified: manual group 5c spike, run by the owner outside CI)

#### Scenario: Forwarder caps
- **WHEN** a run sends its 401st request, or asks for a model outside `forwarder_models`
- **THEN** the forwarder answers 429 or 403, nothing is forwarded, and the run's blocked reason names the cap (unverified)

#### Scenario: Token mode notice
- **WHEN** `claude_credential` is `token`
- **THEN** the run's environment holds the plan token, the proxy allows `api.anthropic.com` and nothing else beyond registries, the owner gets a DM naming token mode, and `team-status` shows `claude credential: token` (from user)

#### Scenario: Private repo egress
- **WHEN** a run for a private repo requests CONNECT to `eng_sandbox_domains` hosts or to `api.github.com`
- **THEN** both are refused, and the configured package registries still answer (from user)

#### Scenario: Hostile proxy log text
- **WHEN** a denied request's host name carries a fence token, a mention or control characters and is reported in a blocked comment
- **THEN** the comment carries the cleaned, neutralised text and no fence token (escape case 24)

### Requirement: Declared crossings into a run
Only these SHALL enter a run: the seeded clone, `/in`, `/run-config`, the validated role `env` names, role `mcp_servers` running inside the runner, a dummy Claude token, and the owner's plan OAuth token only in token mode. `team_config_load` SHALL refuse a role `env` name, or an `mcp_servers` entry's `env` name, matching a credential pattern (`TOKEN`, `KEY`, `SECRET`, `PASSWORD`, `_PAT`, any case). It SHALL refuse an `mcp_servers` `command` that does not resolve under the runner's read-only binds. The threat model in `docs/team.md` SHALL list these crossings.

#### Scenario: Credential-looking role env
- **WHEN** a role declares `env: ["NPM_TOKEN"]` or an MCP server with `env: {"API_KEY": "..."}`
- **THEN** config load exits 2 with `team: config: roles.<name>: credential-like env name <NAME>`

### Requirement: Own clone per run
`team_git_seed` SHALL be the only git helper used on a run's `/work`, and only before the run starts, on an empty directory not yet mounted. It SHALL clone the host-only cache with `--no-local --no-hardlinks --no-checkout`, with `protocol.file.allow=always` scoped to that command alone. It SHALL check out the base sha resolved by `team_read_trusted`, set `user.name` and `user.email` to `team_identity`, and set `remote.origin.url` to the repo's GitHub HTTPS URL. The cache SHALL never be mounted into or linked from a run. After the run has started the host SHALL never run git, or any command that reads repository configuration, in `/work`. A resume SHALL mount the same `/work`. `--gc` SHALL run `chmod -R u+rwX` on a run directory and then delete it, without running git in it and without following symlinks.

#### Scenario: Planted config does not reach the next issue
- **WHEN** a run sets `core.fsmonitor`, `core.hooksPath` or `core.sshCommand`, or adds a `post-checkout` hook, and the next tick seeds another issue in the same repo
- **THEN** no canary runs and the cache's config is unchanged (from code: `prepare_clone` and `prepare_worktree` share the clone today; escape cases 1 to 4)

#### Scenario: Gc does not run git in a run directory
- **WHEN** `team-dispatch --gc` removes the run directory of a merged PR whose `/work` has `core.fsmonitor` set
- **THEN** the directory is deleted and no canary runs (from code: `--gc` calls `safe-worktree-remove`, which runs `git status` today)

#### Scenario: Run removed its own permissions
- **WHEN** a run left a directory under `/work` with mode 000
- **THEN** `--gc` still deletes the run directory

#### Scenario: Seeded origin
- **WHEN** a run is seeded
- **THEN** `/work`'s `remote.origin.url` is the GitHub HTTPS URL, never the cache path

#### Scenario: Gitfile or symlinked .git
- **WHEN** a run replaces `/work/.git` with a gitfile pointing at the cache, or with a symlink
- **THEN** no host command follows it (escape case 5)

### Requirement: One-time cache re-seed
The first dispatcher run after this requirement lands SHALL move every directory under `$TEAM_STATE_DIR/repos` and every engineer worktree to `$TEAM_STATE_DIR/quarantine/<date>/` with a plain move. It SHALL re-clone each cache from GitHub, and SHALL run no git command in any quarantined directory. A run whose worktree was quarantined SHALL be concluded `superseded` and re-run fresh from its recorded approved text, never resumed or pruned. `--gc` SHALL delete a quarantine older than 14 days without running git.

#### Scenario: Tainted cache
- **WHEN** an existing cache has `core.fsmonitor` set and the migration runs
- **THEN** the cache is moved aside, a fresh clone from GitHub replaces it, and no canary runs (unverified)

#### Scenario: Handoff in flight
- **WHEN** a run in `handoff` has a worktree at migration time
- **THEN** it is concluded `superseded`, its issue is re-run in a new run directory from the approved text, and the old worktree is never touched by git

### Requirement: Host inputs and copy-out
Before each start or resume the host SHALL create `/in` fresh in host-owned state, write the fenced inputs there (plus `HANDOFF.md` from its host-owned copy on a resume) and mount it read-only. The run SHALL find `/in`, `/out` and `/work` through `TEAM_IN`, `TEAM_OUT` and `TEAM_WORK`, which hold the host paths before the runner applies. The host SHALL never write into `/out` or `/work`. The host SHALL read `/out` only after the run's process tree has exited, through `team_out_copy`. The expected names SHALL be `result.json` (16 KB), `pr-body.md` (64 KB), `HANDOFF.md` (64 KB), `branch.bundle` (`handback_max_mb`) and `proof/*.png`. `HANDOFF.md` SHALL be required for status `handoff` and `question`, and its copy SHALL be kept as `runs/<key>/handoff.md` in host-owned state. For each expected name it SHALL check, without following links, that the entry is a regular file with link count 1 and size within its cap. It SHALL copy the file with a read bounded at cap+1 bytes into host scratch and validate only the copy. A symlink, FIFO, socket, device, directory, hardlinked file or oversized file SHALL be refused with `out file refused: <name>: <reason>` and the run `failed`.

#### Scenario: Symlinked PR body
- **WHEN** `/out/pr-body.md` is a symlink to `~/.config/gh/hosts.yml`
- **THEN** it is refused with `out file refused: pr-body.md: not a regular file` and nothing is read through it (escape case 9)

#### Scenario: FIFO result
- **WHEN** `/out/result.json` is a FIFO
- **THEN** it is refused without opening it, and the dispatch lock is released on time (escape case 9)

#### Scenario: Handoff carried through the host
- **WHEN** a run ends `handoff` with a regular `HANDOFF.md`, and the next tick resumes it
- **THEN** the host keeps its copy, writes it to the fresh `/in/HANDOFF.md`, and never reads the earlier `/out/HANDOFF.md` again (from code: the host reads `HANDOFF.md` from the run directory by name today)

#### Scenario: Hardlink and oversize
- **WHEN** `/out/result.json` has link count 2, or `/out/pr-body.md` is over its cap
- **THEN** each is refused with its reason (escape case 9)

### Requirement: Artifact hand-back and host push
A run SHALL never push or call a GitHub write API. For status `pr` it SHALL write `/out/branch.bundle` with `git bundle create /out/branch.bundle refs/heads/team/<key> ^<base>`, plus `/out/result.json` and `/out/pr-body.md`. `result.json` SHALL be accepted only as one object with `status` in `pr`, `handoff`, `question` or `blocked`, carrying only that status's keys (`title` and `summary`; `question`; `reason`), with bounded strings and no fence token. While engineers still push, before the host push lands, a `pr` status MAY also carry the legacy `pr` URL, checked as today. Anything else SHALL fail the run with `invalid result file: <reason>`. In a fresh host-owned scratch clone, the host SHALL verify and fetch the bundle through `team_git_trusted` with `transfer.fsckObjects` and `fetch.fsckObjects` and no submodule recursion. It SHALL refuse the bundle (`bundle refused: <reason>`) when it holds any other ref, its history lacks the base, it exceeds `handback_max_mb`, or an object fails fsck. The push SHALL use the HTTPS remote the host sets, with credential helpers cleared and `!gh auth git-credential` passed at command-line scope on that one command. It SHALL be a plain, non-force push of `refs/heads/team/<key>`. The PR SHALL be opened with `gh pr create --head team/<key> --title <neutralised title> --body-file <host-built body>`. The body SHALL be the neutralised `pr-body.md` followed by the host's `Fixes #<n>` line, and SHALL contain `## Lessons`.

#### Scenario: Valid hand-back
- **WHEN** a run writes a valid result with a title, a one-ref bundle on the base and a body with `## Lessons`
- **THEN** the host pushes `team/<key>`, opens the PR with the neutralised title and body and records its URL (from code: today the engineer pushes and opens the PR itself, `claude/agents/eng.md`)

#### Scenario: Bundle with an extra ref
- **WHEN** the bundle also holds `refs/heads/main`, a tag, or `HEAD`
- **THEN** nothing is pushed and the run is `failed` with `bundle refused: unexpected ref <ref>` (escape case 10)

#### Scenario: Unrelated history
- **WHEN** the bundle's branch does not contain the base sha
- **THEN** nothing is pushed and the run is `failed` with `bundle refused: base not in history` (escape case 10)

#### Scenario: Result file with an extra key
- **WHEN** the host push has landed and `result.json` is `{"status":"pr","pr":"https://..."}`, or at any time `{"status":"pr","url":"https://..."}`
- **THEN** the run is `failed` with `invalid result file: unexpected key pr` (or `url`) (from code: `finalize_result` accepts any object with a string `status` today; escape case 11)

#### Scenario: Mentions in title and body
- **WHEN** the title or body holds `@someone`, `#123` or `closes #9`
- **THEN** the posted PR carries them neutralised, and the only issue link is the host's own `Fixes #<n>` (escape case 11)

### Requirement: Host checks before push
Before any push, the host SHALL check the commits in `<base>..team/<key>` in its scratch clone.
- Changed paths SHALL come from `git diff --name-status --no-renames -z <base> team/<key>`, counting additions, modifications, deletions and type changes. A change to `.github/`, `.devcontainer/`, `.husky/`, `.githooks/`, `lefthook.yml`, `.gitattributes`, `.gitleaks.toml`, a root `action.yml` or `action.yaml`, `.gitlab-ci.yml`, `.circleci/`, `.buildkite/`, `Jenkinsfile`, `azure-pipelines.yml`, any `CODEOWNERS`, `.claude/`, `.mcp.json` or `.pre-commit-config.yaml` SHALL NOT be pushed unless the role sets `allow_ci_paths: true`. The run SHALL be `blocked` with `needs-human: change to <path>`, the bundle kept, and the comment listing the paths.
- `gitleaks` SHALL run over the range with the host's config and `--redact`. A finding SHALL refuse the push with `secret found`, and the secret SHALL never be quoted.
- Every commit message SHALL pass the owner's commit-msg rules, run on each message as a file.
- Every commit's author and committer SHALL equal `team_identity`.
- The host SHALL read the autonomy dial file written by `autonomy-toggle.sh`. When the file is at the level that blocks pushes, or is unreadable, the host SHALL push nothing, and the run SHALL be `blocked` with the dial's reason and the bundle kept. The only ref the host pushes SHALL be `refs/heads/team/<key>`.
- The push deny rules in the engineer's script-written settings SHALL be read from `claude/settings.example.json` when the settings are written.

#### Scenario: Workflow edit
- **WHEN** the bundle edits `.github/workflows/ci.yml` and the role has no `allow_ci_paths`
- **THEN** nothing is pushed, the run is `blocked` with `needs-human: change to .github/workflows/ci.yml`, and the bundle is kept (from user: self-hosted runners hold secrets; escape case 21)

#### Scenario: Workflow renamed away
- **WHEN** the bundle renames `.github/workflows/ci.yml` to `docs/ci.yml`, or deletes it
- **THEN** the change is held as `needs-human: change to .github/workflows/ci.yml` (escape case 21)

#### Scenario: Planted secret
- **WHEN** a commit in the range adds a string gitleaks detects
- **THEN** nothing is pushed and the comment says `secret found` without the value (escape case 22)

#### Scenario: Claude co-author or foreign author
- **WHEN** a commit message carries a `Co-Authored-By: Claude` trailer, or a commit's author differs from `team_identity`
- **THEN** nothing is pushed and the run is `failed` with the rule named (from user: owner commit rules; escape case 22)

#### Scenario: Autonomy dial off
- **WHEN** the owner's dial stops pushes and a run hands back a valid bundle
- **THEN** nothing is pushed, the run is `blocked` with the dial's reason, and the bundle is kept (from code: docs/team.md says "go less" stops engineers pushing through the guard hooks)

### Requirement: Screenshot proof upload
For a role with `proof: "screenshots"`, the host SHALL accept up to `proof_max_files` (default 6) files from `/out/proof/`. Each file SHALL pass `team_out_copy`, a PNG signature check, `proof_max_kb` and a redacted gitleaks scan. The host SHALL commit the files with `team_identity` to an orphan ref `team-proof/<key>` in its scratch clone, push that ref, and build the image markdown for the `## Proof` section itself. feat-50's renderer check SHALL run on the host-built body. A file that fails any check SHALL be refused by name and the run `blocked`.

#### Scenario: Not a PNG
- **WHEN** `/out/proof/after.png` is a shell script, or there are 7 files
- **THEN** the run is `blocked` with `proof refused: after.png: not a PNG` or `proof refused: too many files` (escape case 25)

### Requirement: Trusted reads by sha
Any repo file or ref whose content the host acts on SHALL be read by `team_read_trusted`, through `gh api repos/<repo>/contents/<path>?ref=<sha>`. That covers the repo's `.claude/team.json`, the `CLAUDE.md` given to the chief-answer or lead pass, the base sha for seeding, and content prefetched into `/in`. The sha SHALL be one the host resolved through `gh api` or recorded itself. It SHALL never read from a local clone, a local ref, `$TEAM_STATE_DIR` or a run directory, and it SHALL fail on an API error without fallback. A missing file SHALL be reported as missing.

#### Scenario: Rules read by sha
- **WHEN** the chief-answer input is built while the cache has a moved `refs/remotes/origin/HEAD` and a `refs/replace` object
- **THEN** the `CLAUDE.md` given to the pass is the one at the default branch's sha on GitHub (from code: `git show origin/HEAD:CLAUDE.md` in the cache today; escape cases 6, 7)

#### Scenario: API error does not fall back
- **WHEN** the contents call fails with a 502
- **THEN** the read fails with the API error and no local copy is used

### Requirement: Small hardened host git
Every other git command a team script runs SHALL go through `team_git_trusted`. It SHALL set `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_NO_REPLACE_OBJECTS=1` and `GIT_TERMINAL_PROMPT=0`. It SHALL pass `-c core.hooksPath=/dev/null -c core.fsmonitor=false -c protocol.file.allow=never`. It SHALL refuse a target under the run root, or one whose `.git` is a file or a symlink.

#### Scenario: Target inside a run directory
- **WHEN** a script calls `team_git_trusted -C <run root>/<key>/work status`
- **THEN** it exits non-zero with `refusing git in a run directory` and git is not started

### Requirement: Setting sources per pass
Every host pass (reviewer, chief-answer, librarian, miner) SHALL run with `--setting-sources ""`, a script-written `--settings` and `--agents` built from the installed card. The reviewer SHALL receive the PR diff, fetched by the host from GitHub, fenced on stdin, with `--tools ""`, an empty scratch cwd and no `--add-dir`. A pass that keeps `Read`, `Grep` or `Glob` SHALL run on a scratch copy with `blockReadsOutsideWorkingDirectories`, `disableAllHooks`, and denies for the home directory and system paths. Until the runner applies (group 5a), engineer runs SHALL keep the owner's user settings, and the script-written `--settings` SHALL also carry the guard hooks (`autonomy-gate`, `gate-self-merge`, `block-secrets`) and the push deny rules. Inside the runner, engineer runs SHALL use `--setting-sources ""`. A role's skills SHALL come only from its declared `skills` list, mounted read-only.

#### Scenario: Reviewer pass
- **WHEN** the dispatcher starts the reviewer pass
- **THEN** its argv holds `--setting-sources ""` and `--tools ""` and no `--add-dir`, its cwd is an empty scratch directory, and its stdin holds the fenced diff (from code: the reviewer runs with `Read Grep Glob`, cwd at the worktree and `--add-dir $io` today)

#### Scenario: Run-written project settings
- **WHEN** a run writes `.claude/settings.local.json` with a `Stop` hook and a `.mcp.json`, and is then resumed and reviewed
- **THEN** neither the resumed run nor the reviewer loads them, and no canary runs (from code: resume and reviewer load project settings today; escape case 18)

#### Scenario: Guard hooks before the runner
- **WHEN** an engineer run starts before group 5a has landed
- **THEN** its script-written settings carry the guard hooks and push deny rules, so a user settings file without them still blocks a push to the default branch (unverified)

### Requirement: Librarian works on a copy
The librarian model run SHALL work, under the confinement for passes with Read, on a scratch copy of `lessons/` that holds no `.git`. The script SHALL copy back only `lessons/*.md` regular files that pass `team_out_copy` rules and validation, and SHALL commit and push them with `team_git_trusted`. The model SHALL never run inside `$TEAM_CONFIG_DIR`.

#### Scenario: Planted files in the copy
- **WHEN** the librarian run writes `.git/config`, a symlink, or a file outside `lessons/` in its copy
- **THEN** none of them is copied back, and the commit holds only validated lesson files (from code: `bin/team-librarian` runs the model in `$TEAM_CONFIG_DIR` today)

### Requirement: Escape suite and call-site registry
The test suite SHALL include escape tests that run the real host code paths against a fake model that plants one escape per case. The paths are: tick, seed, copy-out, hand-back, host checks, resume, gc, migration, librarian and chief-answer input. Each test SHALL assert that a canary never ran and no planted state was trusted. Cases that need a working `bwrap` SHALL print `skip (no bwrap)` when it is unavailable, never `ok`. A registry test SHALL list every `claude -p` call site in `bin/` and fail on one that does not go through `team_run_isolated`, does not pass `--tools ""` literally, and is not a registered confined pass. A pass granted `Read` SHALL never count as no-tool.

#### Scenario: Read pass registered as no-tool
- **WHEN** a call site passes `--allowedTools "Read Grep Glob"` without the confinement set
- **THEN** the registry test fails and names the file and line

#### Scenario: bwrap missing in CI
- **WHEN** the escape suite runs where bwrap cannot create namespaces
- **THEN** the runner cases print `skip (no bwrap)`, and the host-side cases still run and pass
