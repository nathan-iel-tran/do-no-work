## Context

The team scripts run untrusted model processes. Each process reads text anyone can write (issue bodies, PR comments, repo files, dependencies) and, in the engineer roles, runs code from the repo it builds (`npm`, `npx`, `make`, tests). Today that process runs as the owner's user, with the owner's `HOME`, `gh` login and ssh keys. It writes inside a linked worktree of a clone cache that the host's own git commands use later. Every review round on feat-48, feat-50, feat-51 and feat-52 found a new path from "the model wrote X" to "the host trusted X". This change sets the boundary once.

Evidence trail: [`research.md`](research.md) (sourced facts, the trust-point inventory, user-supplied facts, inference).

**Boundary statement.** A model run is untrusted from the moment it starts. The host (the dispatcher and the other `team-*` scripts, holding `gh`, ssh, `pass`-backed setup and the state directory) trusts exactly three things:

1. GitHub, read through `gh api` at a commit sha the host resolved itself.
2. Its own files, in directories no run can write.
3. A run's hand-back (one git bundle, one `result.json`, named text files in the run directory), each read as untrusted data through a validator and never executed. Git never runs in a directory the run could write.

## Threat model

What a run can write, and what the host trusts afterwards. This section is the template the new plan check requires (see the `software-team` delta).

| A run can write | Today the host then | After this change |
|---|---|---|
| Its worktree's `.git` gitfile, and through `commondir` the shared clone's `config`, `hooks/`, `refs/`, `objects/info/alternates` | runs `git fetch` and `git worktree add` in the shared clone for the next issue (`bin/team-dispatch` `prepare_clone`, `prepare_worktree`), so a planted `core.fsmonitor`, `core.hooksPath` or hook runs with the owner's credentials | the run's clone is its own, made for it and never used by host git. The cache is never mounted into a run |
| Files in its worktree | runs `safe-worktree-remove`, which runs `git status` and `git log` inside the worktree (`fsmonitor` fires) | the host deletes the run directory without running git in it |
| Refs and replace objects in the shared clone | reads `CLAUDE.md` at `origin/HEAD` for the chief-answer pass (`bin/team-dispatch` `git show origin/HEAD:CLAUDE.md`); feat-48 read the allowlist from refs | reads both through `gh api .../contents?ref=<sha>` |
| `$TEAM_STATE_DIR` (same uid, no sandbox) | feat-48 read a git-config baseline there | the state directory is not mounted into a run, and no policy is read from it |
| Anything `HOME` can reach: `~/.config/gh`, `~/.ssh`, `~/.claude*` (agent memory), `~/.profile` | nothing to trust: the run already holds those credentials. It can apply `ready` or post an answer as the owner, which passes the label-actor check | the run has a throwaway `HOME`. Only the Claude token crosses in |
| `result.json`, `pr-body.md`, `HANDOFF.md` in the run directory | parses `result.json` with `jq` and trusts the PR URL after a check | validates against a closed schema. The PR is opened by the host, so there is no URL to trust |
| GitHub, through `git push` and `gh pr create` | n/a: the run does it | the run cannot. The host pushes the bundle's single branch from a fresh host-owned clone and opens the PR |
| `.claude/settings.local.json`, `.mcp.json` in its tree; `package.json` scripts | the owner's user hooks (`stop-gate`, `auto-ff-pull`) run them unsandboxed; the reviewer pass and a resume load the project settings | every pass loads no settings sources (D6). The reviewer reads a host copy of the diff, not the run's tree |
| Markdown that a host parser reads | fixed in feat-50 by asking GitHub's renderer | unchanged. The rule becomes general: ask GitHub, never a local parser |
| A full or read-only temp directory | here-string hooks fail open (#108) | an escape case runs every hook with no writable temp directory |

## Goals / Non-Goals

Goals: remove the class at the architecture level, so a reviewer checks a short list of crossings instead of every file read; work on the WSL laptop now and move unchanged to an always-on Linux dev VM with a container per run; one runner and one set of primitives every script must use; a CI suite that fails when any crossing regresses.

Non-goals: see the proposal. No microVM now, no rootful Docker, no `sudo` in scripts, no settings-file edits, no guard-hook changes.

## Alternatives

Ranked by how much of the class each one removes (architecture, then checks, then prose).

| Option | Removes the class? | Trade-offs | Verdict |
|---|---|---|---|
| A. Keep patching per finding (status quo) | No. Each fix closes one path | Zero migration. About 12 review rounds in one day, and the inventory still finds open paths on `main` | Rejected |
| B. Hardened host git (`-c core.fsmonitor=false -c core.hooksPath=/dev/null`, `GIT_NO_REPLACE_OBJECTS`, `safe.directory`) while host git still runs in agent-writable trees | Partly. It is a denylist | Git has many config keys that run programs (`core.sshCommand`, `core.pager`, `diff.external`, `filter.*`, `credential.helper`, `gpg.program`, `alias.!`), and only system, global and command-line scopes are protected. `safe.directory` checks ownership only, so a same-uid writer passes. New keys and CVEs keep arriving (GitSpawn, Sep 2026) | Rejected as the boundary. Kept as `team_git_trusted`, defence in depth on host-owned repos |
| C. Claude Code's Bash sandbox as the boundary (PR #92) | No | Anthropic's docs say it is not a security boundary. Read, Edit, Write, hooks and MCP servers run outside it. `gh` and git-https credentials and env vars are not hidden. It fails open unless `failIfUnavailable` is set | Rejected as the boundary. Kept inside the runner as an extra layer |
| D. MicroVM per run (Firecracker, Vercel Sandbox, E2B, Modal) | Yes, plus kernel isolation | Firecracker needs `/dev/kvm` access (the owner is not in the `kvm` group, and joining needs `sudo`). Hosted sandboxes need cloud credentials on the dispatcher host and a vendor account | Deferred. The runner is pluggable (`runner` config) so it can be added later |
| E. Rootful Docker | Yes, for the run | Docker is installed with a root `dockerd`. Membership of the `docker` group is root-equivalent, which breaks the owner's rootless rule | Rejected |
| **F. Credential-free runner + artifact hand-back + trusted reads by sha (chosen)** | Yes | One runner and two primitives to build. The engineer loses push and `gh` writes. The host owns push, PR creation and the autonomy-dial check | **Chosen** |

Ideas from the brief, evaluated:
1. Shared safe primitives: adopted (`team_run_isolated`, `team_read_trusted`, `team_git_trusted`, `team_handback_accept`). They are the only crossings.
2. Adversarial escape suite in CI: adopted, plus a structural test that every `claude -p` call site goes through the runner or is a no-tool pass with `--setting-sources ""`.
3. Threat-model section checked at plan time: adopted as a mechanical check in feat-55's plan checklist and a proposal rule in `openspec/config.yaml`. It is prose plus a presence check, so it ranks below 1 and 2.
4. Librarian lessons: adopted as seeds in `examples/team/lessons/`, each naming the check that enforces it. Lowest rank: lessons inform, they do not enforce.
5. Container or microVM with no host credentials: adopted as the container level now, microVM later.

## Decisions

### D1. One runner, `team_run_isolated`
`bin/team-run-isolated` (sourced helpers in `bin/team-lib.sh`) starts every engineer-class run: `eng`, roles such as `designer`, and the feat-52 `mechanic`. Backends are picked by config key `runner` (`auto`, `podman`, `bwrap`, `seatbelt`). `auto` uses Podman when `podman info` works rootless, then bubblewrap with `socat`, then (macOS) `sandbox-exec`. With none available the run ends `blocked` with `no isolated runner: <what is missing>` before any clone is made. There is no unsandboxed fallback: `allow_unsandboxed_checks` from PR #92 is dropped.

Every backend gives the run the same view:
- `/work`: the run's own clone, writable.
- `/io`: the run directory, writable. It holds `issue.md`, `answer.md`, `comments.md`, `checks.md` (all fenced), and `result.json`, `branch.bundle`, `pr-body.md`, `HANDOFF.md` written by the run.
- `/run-config`: read-only. It holds the `--settings` file, the agent card, and the skills the role declares.
- `HOME` is an empty tmpfs or throwaway directory. The environment is built with `env -i`: `PATH`, locale, `TERM`, `HOME`, `TMPDIR`, `CLAUDE_CODE_OAUTH_TOKEN` (or `ANTHROPIC_API_KEY`), `HTTPS_PROXY`/`HTTP_PROXY`, and the role's validated `env` names. No `GH_TOKEN`, no `SSH_AUTH_SOCK`, no Docker socket, no `$TEAM_STATE_DIR`, no clone cache.
- Network: none, except an HTTP(S) CONNECT proxy on the host that allows only the configured domains (Anthropic API, package registries, `eng_sandbox_domains`). The proxy is reached over a Unix socket bound into the run. If the proxy is not up, the run is `blocked`.

Backend specifics:
- **Podman (rootless):** `podman run --rm --userns=keep-id --cap-drop=ALL --security-opt=no-new-privileges --read-only --tmpfs /tmp --tmpfs $HOME --network=none --pids-limit --memory` plus the three mounts and the proxy socket, from a pinned image built by `team-run-isolated build` (git, node, python, go, the Claude CLI, `socat`). The image digest goes in the run record.
- **bubblewrap:** `bwrap --unshare-all --die-with-parent --new-session --ro-bind /usr /usr` (plus the minimal `/etc`, `/bin`, `/lib*` set), `--tmpfs $HOME --tmpfs /tmp --proc /proc --dev /dev`, binds for `/work`, `/io` and `/run-config` (read-only), and `socat` inside bridging `127.0.0.1:<port>` to the proxy socket. `--unshare-all` drops the network, so the proxy is the only way out. A seccomp filter is not added in the first cut; see Open questions.
- **sandbox-exec (macOS):** a generated profile with the same file rules, network allowed only to the local proxy port. This reuses PR #92's profile generator.

Claude Code's own Bash sandbox (PR #92's settings) stays switched on inside the run as a second layer, never as the boundary.

### D2. Each run gets its own clone; the cache is host-only
`prepare_clone` keeps the cache under `$TEAM_STATE_DIR/repos` but makes it host-only: no run ever sees it. For each new run the host makes `/work` with `team_git_trusted clone --no-local --no-hardlinks --no-checkout <cache> <rundir>/work`, then checks out the base sha it resolved through `team_read_trusted`. `--no-local` copies objects through the pack protocol, not hardlinks, so a run cannot reach cache objects. The host never runs git in `/work` again. A handoff or question resume mounts the same `/work`. `--gc` deletes run directories of closed issues and merged or closed PRs with a plain recursive delete, and stops calling `safe-worktree-remove` for them.

### D3. Artifact hand-back, and the host pushes
The run ends by writing `/io/branch.bundle` (`git bundle create /io/branch.bundle <base>..HEAD` on one branch, `team/<key>`) and `result.json`. `team_handback_accept` then:
1. Validates `result.json` against a closed schema: `status` in `pr|handoff|question|blocked`, bounded strings, no extra keys. `pr` no longer carries a URL.
2. For `pr`: makes a fresh scratch clone from the cache (host-owned, never mounted), runs `team_git_trusted bundle verify` and `fetch` of the bundle with `transfer.fsckObjects=true`, `fetch.fsckObjects=true` and no submodule recursion, and requires exactly one ref named `refs/heads/team/<key>`, whose history contains the base sha. It refuses a bundle over `handback_max_mb`, and it refuses a change to `.gitmodules` unless the role allows it.
3. Checks the autonomy dial and the push guard's rules host-side (the run no longer loads the owner's hooks), then pushes `team/<key>` to `origin` with a plain, non-force push.
4. Checks `pr-body.md` (size, `## Lessons`, and for screenshot roles GitHub's renderer as in feat-50), then runs `gh pr create --head team/<key> --body-file <host copy>`.

### D4. Trusted reads by sha
`team_read_trusted <repo> <path> [<sha>]` resolves the default branch head with `gh api repos/<repo>/git/ref/heads/<default>` (or uses the given sha) and reads `gh api repos/<repo>/contents/<path>?ref=<sha>`, decoding the base64 content and failing on any API error. It never falls back to a local read. Users: feat-48's `.claude/team.json`, the chief-answer pass's `CLAUDE.md`, the base sha for D2, and feat-55's planning checkout (which becomes a D2 clone at a trusted sha).

### D5. Hardened host git for host-owned repos
`team_git_trusted` wraps every host git call. It sets `GIT_CONFIG_NOSYSTEM=1` and `GIT_CONFIG_GLOBAL=/dev/null`, adds `-c core.hooksPath=/dev/null -c core.fsmonitor=false -c safe.bareRepository=explicit -c protocol.file.allow=never -c submodule.recurse=false -c core.sshCommand=<fixed>`, and sets `GIT_NO_REPLACE_OBJECTS=1`, `GIT_TERMINAL_PROMPT=0` and `GIT_CEILING_DIRECTORIES`. It refuses a target whose `.git` is a file or a symlink. It is defence in depth. D2 and D3 are what make it unnecessary for safety.

### D6. Every model pass loads no settings sources
Every `claude -p` started by a team script passes `--setting-sources ""` and only the script-written `--settings`, with `--agents` built from the installed card, as feat-51 does today. This covers the reviewer, chief-answer (lead engineer), librarian and miner passes, and the engineer runs inside the runner. A structural test fails CI on any `claude -p` in `bin/` that lacks it. Skills a role needs (the designer's) are declared in the role's `skills` list and mounted read-only under the run's `HOME/.claude/skills`, instead of coming from the owner's user config.

### D7. The librarian works on a copy
The librarian model run today has Write and Edit in `$TEAM_CONFIG_DIR`, a git repo the script then commits and pushes from. Under D1 it runs on a scratch copy of `lessons/` only. The script copies back the changed lesson files that pass validation and commits them with `team_git_trusted`. The model never writes inside a git repository the host uses.

### D8. Escape suite and call-site registry
`tests/escape_*_test.sh` run the real host code paths with a fake `claude` that plants one escape per case inside `/work` or `/io`, then let the host continue (the next dispatch tick, hand-back, gc, a resume). Each case asserts that a canary command never ran and the planted state was not trusted. The cases are listed in [`research.md`](research.md#escape-cases). The sandbox cases (reads of host credential paths, writes outside the mounts, network other than the proxy) run against the real backend when one is available on the CI runner, and are reported `skip (no <backend>)` otherwise. The macOS job covers `sandbox-exec`. `tests/escape_registry_test.sh` lists every `claude -p` call site in `bin/` and fails when one is neither a runner call nor a registered no-tool pass.

### D9. Threat model at plan time
`openspec/config.yaml` gains a proposal rule: a change that alters what a model run can write, or what the host reads back, has a `## Threat model` section stating both. feat-55's `team_plan_check` adds one mechanical finding: an issue whose declared `files` match the boundary paths (`bin/team-*`, `bin/team-run-isolated`, `claude/agents/*`, `claude/hooks/*`, the runner image) and whose `context` or the phase's change files have no `Threat model` section fails the check. It costs no model call.

### D10. Seeded lessons
`examples/team/lessons/trust-boundary-*.md`: one lesson per class (git config and hooks, worktree commondir, refs and replace, user settings in model passes, local markdown parsers, here-strings and temp files, credentials in the run). Each names the test that now enforces it and carries `last_verified`.

## Migration from today's scripts

Each step lands alone, test first, and leaves the team working:
1. **Primitives and trusted reads** (no behaviour visible to runs): `team_read_trusted` and `team_git_trusted`. The chief-answer `CLAUDE.md` read and `prepare_clone` switch to them.
2. **Settings sources:** D6 for every pass, plus the registry test.
3. **Own clone per run:** D2. The shared-cache commondir hole and the `safe-worktree-remove` fsmonitor path close here, before any container exists. Escape cases for config, hooks, fsmonitor, gitfile, replace refs and alternates go green.
4. **Hand-back:** D3. `eng.md` and the role cards stop pushing and opening PRs. `DEFAULT_TOOLS` drops `gh pr create`, `gh pr view`, `gh issue view` and `gh pr checks`. The host writes the issue, approved comments and later check results into `/io`.
5. **Runner, bubblewrap backend:** D1 on Linux with `bwrap` and `socat`, plus the proxy. Credential-path and network escape cases go green. From here a run holds no credentials.
6. **Runner, Podman and macOS backends,** image build, `dnw-doctor` checks.
7. **Roles and the mechanic** on the runner (skills mounting). PR #104's `sandboxed()` is removed.
8. **Librarian on a copy** (D7).
9. **Threat model and lessons** (D9, D10), after feat-55 lands.

Open PRs:
- **#88 (feat-48 permissions):** keep `.claude/team.json`, the validator and `env -i`. Read the file through `team_read_trusted` at the resolved default-branch sha. Drop the refs fallback (`origin/HEAD`, `refs/dnw/default`) and the git-config baseline under `$TEAM_STATE_DIR`: after step 3 nothing a run writes reaches a host git config. The `git config` and `git -c` deny rules can stay as noise reduction, not as protection.
- **#92 (feat-48 sandbox):** the Claude Code sandbox settings stay as an inner layer. Its gate sandbox must stop binding the host `/tmp`, where the dispatcher's `$SCRATCH` lives (T19). It does not hide `~/.config/gh`, so it does not stop T15. `allow_unsandboxed_checks` and the unsandboxed path go. The `.git/config`, `.git/hooks` and shared-`.git` write rules become unnecessary after step 3 and are removed with it. The macOS profile generator moves into the `seatbelt` backend.
- **#104 (feat-52 mechanic):** `sandboxed()` is replaced by `team_run_isolated`. The mechanic's tests run inside the runner on its own clone and it hands back a bundle. Until step 7 lands, #104 should not run host git in a directory its sandboxed tests could write: run the tests on a copy, or hold the merge.

## Mapping to the always-on dev VM

The owner plans an always-on Linux VM with one container per engineer run. The design maps one to one:
- Dispatcher, state directory, cache and proxy run on the VM under the owner's user, with systemd user timers.
- `runner: podman` (rootless, native Linux, cgroup v2). It is the plan's "container per run" level. bubblewrap is its fallback level, and a microVM backend is its optional third level.
- The host trusts only GitHub (by sha) and the hand-back. A verifier container (feat-53) uses the same runner, with a preview-bypass token as its only secret.
- Nothing in the runner depends on WSL. The laptop and the VM differ only in which backend `auto` picks.

## Risks / Trade-offs
- The Claude token is inside the run, and the Anthropic API host is an allowed domain, so a hostile run can exfiltrate the token. This is the same as today, minus every other credential. See Open questions.
- Allowed registry domains are exfiltration channels for repo data. Repo data is already public for public repos. For private repos the allowlist should be narrow.
- bubblewrap shares the host kernel and has no seccomp filter in the first cut. A kernel exploit escapes it. Podman with its default seccomp profile narrows that.
- Engineers lose a feedback loop: they cannot read CI themselves. The host feeds check results into `/io` on a resume (feat-53 fix attempts).
- Per-run clones cost disk and time on large repos. `--no-local` clones from a local cache are fast. Measure in step 3.

## Open questions
1. **Podman install.** Rootless Podman needs `podman` and `uidmap` (`newuidmap` is missing on the laptop), installed once by the owner with `sudo apt install podman uidmap`. No script runs it. If the owner declines, the bubblewrap path needs only `bwrap` and `socat` from Homebrew (no `sudo`; `bwrap` already works on the laptop) and gives the same view, without seccomp and without an image. Which is the default on the laptop?
2. **Engineer rights to GitHub.** The recommendation is that the engineer loses `gh` and push entirely. What it still needs, and how the host provides it:
   - Issue text and approved comments: already fenced into `/io`.
   - PR review comments and CI results on a fix round: the host writes them into `/io` as fenced files before a resume.
   - Public docs and other public repos: anonymous HTTPS through the proxy allowlist.

   Should a read-only fine-grained token (contents and issues read, in-scope repos) be offered as an opt-in role setting, or never?
3. **Claude credential in the run.** Options: accept it (today's exposure, minus everything else); a per-run API key with a spend cap; or a host proxy that adds the credential, so the run holds none. The last needs Claude Code to accept `ANTHROPIC_BASE_URL` with a proxy that adds auth, and that is unverified for OAuth tokens. Which one?
4. **The proxy.** Adopt the allowlisting proxy from Anthropic's `sandbox-runtime`, or a small config for an existing proxy (for example tinyproxy with a filter file)? Either way it is host-side, rootless, and fails closed.
5. **seccomp for bubblewrap.** Add a seccomp filter (as `sandbox-runtime` does) in step 5, or rely on Podman for that?
6. **Agent memory.** `eng.md` and `designer.md` use `memory: user`, which today persists in the owner's `~/.claude` across runs and repos and is a cross-issue injection channel. In the runner the memory lives in a throwaway `HOME`. Should it persist per repo in host-owned storage that is mounted read-only, or not at all (recommended)?
7. **Open PR order.** Rework #88, #92 and #104 onto steps 1 to 3 before they merge (recommended), or merge them with the narrow fixes above and migrate afterwards?
