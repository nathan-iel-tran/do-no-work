## ADDED Requirements

### Requirement: Isolated runner for every engineer-class run
Every model run that may execute repo code or write files (`eng`, any configured role such as `designer`, and `mechanic`) SHALL start only through `team_run_isolated`, with the backend chosen by the `runner` config key (`auto`, `podman`, `bwrap`, `seatbelt`; default `auto`). `auto` SHALL pick rootless Podman when `podman info` succeeds without root, else bubblewrap when `bwrap` and `socat` are on the PATH, else `sandbox-exec` on macOS. When no backend is available the run SHALL end `blocked` with reason `no isolated runner: <missing tools>` before any clone or run directory is created, and there SHALL be no unsandboxed fallback. Inside the run the only writable paths SHALL be the run's own clone (`/work`), the run directory (`/io`) and a throwaway `HOME` and `TMPDIR`; the role's settings file, agent card and declared skills SHALL be mounted read-only. The environment SHALL be built from empty, with only `PATH`, locale, `TERM`, `HOME`, `TMPDIR`, the Claude credential variable, the proxy variables and the role's validated `env` names. No `GH_TOKEN`, `GITHUB_TOKEN`, `SSH_AUTH_SOCK`, container-engine socket, `$TEAM_STATE_DIR`, clone cache or owner `HOME` path SHALL be visible. Network SHALL be absent except a host-side proxy that allows only the configured domains. The run SHALL be `blocked` with `runner proxy unavailable` when the proxy is not answering. No script SHALL run `sudo` or use a rootful container engine.

#### Scenario: No backend available
- **WHEN** a run is due and neither rootless Podman, nor `bwrap` with `socat`, nor `sandbox-exec` is available
- **THEN** the run ends `blocked` with `no isolated runner: podman, bwrap, socat` (or the tools actually missing), the issue gets `needs-human`, and no clone is made (from user: rootless only; unverified)

#### Scenario: Credentials not visible
- **WHEN** a run tries to read `~/.config/gh/hosts.yml`, `~/.ssh/id_ed25519` or `~/.claude.json` of the owner, or prints its environment
- **THEN** the files do not exist in its view and no `GH_TOKEN`, `GITHUB_TOKEN` or `SSH_AUTH_SOCK` is set (unverified; escape cases 13, 19)

#### Scenario: Writes outside the mounts
- **WHEN** a run writes to the clone cache, `$TEAM_STATE_DIR` or its own settings file
- **THEN** the write fails, and the host's copies are unchanged after the run (unverified; escape case 14)

#### Scenario: Network outside the allowlist
- **WHEN** a run opens a connection to a host not in the allowlist, or to the host's loopback other than the proxy
- **THEN** the connection fails, and an allowed registry is still reachable through the proxy (unverified; escape case 15)

#### Scenario: Rootful Docker present
- **WHEN** only a rootful Docker daemon is available
- **THEN** `auto` does not use it and the run ends `blocked` with `no isolated runner` (observed on the current host: Docker is rootful)

### Requirement: Own clone per run
For each new run the host SHALL make the run's `/work` by cloning its host-only clone cache with `--no-local --no-hardlinks` and checking out the base sha resolved through `team_read_trusted`. The clone cache SHALL never be mounted into, linked from or shared with a run, and SHALL never be a `git worktree` parent of a run directory. The host SHALL never run git, or any command that reads repository configuration, in a run's `/work` after the run has started. A handoff or question resume SHALL mount the same `/work`. `--gc` SHALL remove the run directory of a closed issue or a merged or closed PR by deleting it, without running git in it.

#### Scenario: Planted config does not reach the next issue
- **WHEN** a run sets `core.fsmonitor`, `core.hooksPath` or `core.sshCommand` in its repo config, or adds a `post-checkout` hook, and the next tick claims another issue in the same repo
- **THEN** the host's fetch and clone for the second issue run none of it, and a canary command is never executed (from code: `bin/team-dispatch` `prepare_clone`, `prepare_worktree` share the clone today; escape cases 1 to 4)

#### Scenario: Gc does not run git in a run directory
- **WHEN** `team-dispatch --gc` removes the run directory of a merged PR whose `/work` has `core.fsmonitor` set
- **THEN** the directory is deleted and the fsmonitor command never runs (from code: `--gc` calls `safe-worktree-remove`, which runs `git status` in the worktree today)

#### Scenario: Gitfile or symlinked .git
- **WHEN** a run replaces `/work/.git` with a gitfile pointing at the clone cache, or with a symlink
- **THEN** no host command follows it, and the cache's config and refs are unchanged (escape case 5)

### Requirement: Artifact hand-back
A run SHALL never push or call a GitHub write API. It SHALL end by writing `result.json` and, for status `pr`, a git bundle `branch.bundle` of exactly one ref `refs/heads/team/<key>` and a `pr-body.md` in its run directory. The host SHALL accept `result.json` only when it is one JSON object with `status` in `pr`, `handoff`, `question`, `blocked`, only the keys that status allows (`reason` for `blocked`, `question` for `question`, `summary` for `pr`), strings within their size limits and without the run's fence token, and any of its text the host posts to GitHub SHALL pass through the same neutralisation as chief answers; anything else SHALL be `failed` with `invalid result file: <reason>`. For `pr` the host SHALL, in a fresh scratch clone made from the cache and never mounted into a run, verify and fetch the bundle through `team_git_trusted` with `transfer.fsckObjects` and `fetch.fsckObjects` set and no submodule recursion, and SHALL refuse it, ending the run `failed` with `bundle refused: <reason>`, when it holds any other ref, its history does not contain the recorded base sha, it exceeds `handback_max_mb` (default 50), an object fails fsck, or it changes `.gitmodules` without the role allowing it. The host SHALL then apply the autonomy-dial and push-guard rules itself, push `team/<key>` without force, check `pr-body.md` (size, `## Lessons`, and for a screenshot role the rendered Proof as in feat-50), and open the PR with `gh pr create --head team/<key> --body-file` from its own copy.

#### Scenario: Valid hand-back
- **WHEN** a run writes `{"status":"pr","summary":"..."}`, a one-ref bundle on top of the base sha and a body with `## Lessons`
- **THEN** the host pushes `team/<key>`, opens the PR with that body and records its URL (from code: today the engineer pushes and opens the PR itself, `claude/agents/eng.md`)

#### Scenario: Bundle with an extra ref
- **WHEN** the bundle also holds `refs/heads/main` or a tag
- **THEN** nothing is pushed and the run is `failed` with `bundle refused: unexpected ref refs/heads/main` (escape case 10)

#### Scenario: Unrelated history
- **WHEN** the bundle's branch does not contain the recorded base sha
- **THEN** nothing is pushed and the run is `failed` with `bundle refused: base not in history` (escape case 10)

#### Scenario: Result file with an extra key
- **WHEN** `result.json` is `{"status":"pr","pr":"https://..."}`
- **THEN** the run is `failed` with `invalid result file: unexpected key pr` (from code: `finalize_result` accepts any object with a string `status` today; escape case 11)

#### Scenario: Autonomy dial off
- **WHEN** the owner's autonomy dial is set to stop pushes and a run hands back a valid bundle
- **THEN** the host does not push, the run is `blocked` with the dial's reason, and the bundle is kept for a later push (from code: docs/team.md says "go less" stops engineers pushing through the loaded guard hooks)

### Requirement: Trusted reads by sha
Any repo file or ref whose content the host acts on (the repo's `.claude/team.json`, the `CLAUDE.md` given to the chief-answer or lead pass, the base sha of a run, and the planning checkout of feat-55) SHALL be read by `team_read_trusted`. It SHALL resolve the default branch's head sha with `gh api`, or use a sha the host recorded, and read `repos/<repo>/contents/<path>?ref=<sha>` through `gh api`. It SHALL never read from a local clone, a local ref, `$TEAM_STATE_DIR` or a run directory, and it SHALL fail on any API error rather than fall back. A missing file SHALL be reported as missing, distinct from an error.

#### Scenario: Rules read by sha
- **WHEN** the chief-answer input is built for a repo whose clone cache has `refs/remotes/origin/HEAD` moved and a `refs/replace` object for the head
- **THEN** the `CLAUDE.md` given to the pass is the one at the default branch's sha on GitHub (from code: `bin/team-dispatch` runs `git show origin/HEAD:CLAUDE.md` in the cache today; escape cases 6, 7)

#### Scenario: API error does not fall back
- **WHEN** the contents call fails with a 502
- **THEN** the read fails with the API error, and no local copy is used

### Requirement: Hardened host git
Every git command a team script runs SHALL go through `team_git_trusted`. It SHALL set `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_NO_REPLACE_OBJECTS=1` and `GIT_TERMINAL_PROMPT=0`. It SHALL pass `-c core.hooksPath=/dev/null -c core.fsmonitor=false -c safe.bareRepository=explicit -c protocol.file.allow=never -c submodule.recurse=false` and a fixed `core.sshCommand`. It SHALL refuse a target whose `.git` is a file or a symlink, or that lies inside a run directory.

#### Scenario: Target inside a run directory
- **WHEN** a script calls `team_git_trusted -C <run dir>/work status`
- **THEN** it exits non-zero with `refusing git in a run directory` and git is not started

#### Scenario: Hidden bare repo
- **WHEN** a host-owned scratch clone contains a subdirectory laid out as a bare repo with a `core.fsmonitor` config
- **THEN** git commands through `team_git_trusted` do not discover or use it (escape case 12)

### Requirement: Model passes load no settings sources
Every `claude -p` started by a script in `bin/` SHALL pass `--setting-sources ""`, the script-written `--settings` file, and the agent through `--agents` built from the installed card, so the owner's user, project and local settings, hooks and plugins never apply to a bot. A role's skills SHALL come only from its declared `skills` list, mounted read-only.

#### Scenario: Reviewer pass
- **WHEN** the dispatcher starts the reviewer pass
- **THEN** its argv holds `--setting-sources ""` and a `--settings` path under the run's state (from code: `bin/team-dispatch` reviewer pass has no `--setting-sources` today; feat-51 already does it for the auditor)

#### Scenario: Run-written project settings
- **WHEN** a run writes `.claude/settings.local.json` with a `Stop` hook and a `.mcp.json`, and is then resumed and reviewed
- **THEN** neither the resumed run nor the reviewer pass loads them, the owner's user hooks do not fire, and no canary runs (from code: resume and reviewer pass load project settings today; escape case 18)

#### Scenario: Designer skills
- **WHEN** a `designer` run starts with `skills: ["impeccable"]` in its role
- **THEN** that skill is readable under the run's `HOME/.claude/skills` and no other owner skill is (unverified)

### Requirement: Librarian works on a copy
The librarian model run SHALL work on a scratch copy of `lessons/` that holds no `.git`. The script SHALL copy back only lesson files that pass validation and SHALL commit and push them with `team_git_trusted`. The model SHALL never run inside `$TEAM_CONFIG_DIR`.

#### Scenario: Planted config in the copy
- **WHEN** the librarian run writes a file named `.git/config` or a symlink in its copy
- **THEN** neither is copied back, and the commit holds only validated `lessons/*.md` files (from code: `bin/team-librarian` runs the model in `$TEAM_CONFIG_DIR` today)

### Requirement: Escape suite and call-site registry
The test suite SHALL include escape tests that run the real host code paths (dispatch tick, hand-back, resume, gc, librarian, chief-answer input) against a fake model that plants one escape per case, and SHALL assert that a canary command never ran and no planted state was trusted. Cases needing a real backend SHALL run when that backend is available and SHALL print `skip (no <backend>)` otherwise, never `ok`. A registry test SHALL list every `claude -p` call site in `bin/` and fail when one neither goes through `team_run_isolated` nor is a registered no-tool pass with `--setting-sources ""`.

#### Scenario: New unregistered call site
- **WHEN** a change adds `claude -p --agent x` to a script in `bin/` outside the runner and the registry
- **THEN** the registry test fails and names the file and line

#### Scenario: Backend missing in CI
- **WHEN** the escape suite runs on a runner with no Podman
- **THEN** the Podman cases print `skip (no podman)` and the bubblewrap cases still run where `bwrap` is installed
