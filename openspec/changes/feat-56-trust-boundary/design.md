## Context

The team scripts run untrusted model processes. Each one reads text anyone can write: issue bodies, PR comments, repo files, dependencies. The engineer roles also run code from the repo they build (`npm`, `npx`, `make`, tests). Today that process runs as the owner's uid, with the owner's `HOME`, `gh` login and ssh keys. It writes inside a linked worktree of a clone cache that the host's own git commands use later. Every review round on feat-48, feat-50, feat-51 and feat-52 found a new path from "the model wrote X" to "the host trusted X". This change sets the boundary once.

Evidence: [`research.md`](research.md) holds the trust-point inventory (T1 to T20), the escape cases, sourced facts, user-supplied facts and inference.

**Boundary statement.** A model run is untrusted from the moment it starts. The host means the dispatcher and the other `team-*` scripts. It holds `gh`, the Claude credential and the state directory. It trusts exactly three things:

1. GitHub, read through `gh api` at a commit sha the host resolved itself.
2. Its own files, in directories no run can write.
3. A run's hand-back from `/out`: one git bundle, one `result.json`, one `pr-body.md` and optional PNG screenshots. The host copies each one out without following links, then validates the copy as untrusted data. The host never executes any of it, and never runs git in a directory a run could write.

**Nothing in this change is a boundary until the runner group (group 5) lands.** Before that, the engineer is still the owner's uid, unsandboxed, with the owner's credentials. Groups 1 to 4 close specific host-side paths (trusted reads, own clones, host-side push checks). They do not stop a hostile run that holds the owner's `gh` token. Groups 4 and 5 should land back to back.

## Threat model

What a run can write, and what the host trusts afterwards. This table is the template that `openspec/config.yaml`'s new proposal rule asks for (D9).

| A run can write | Today the host then | After this change |
|---|---|---|
| Its worktree's `.git` gitfile, and through `commondir` the shared clone's `config`, `hooks/`, `refs/` and `objects/info/alternates` | runs `git fetch` and `git worktree add` in the shared clone for the next issue, so `core.fsmonitor`, `core.hooksPath` or a hook runs as the owner (T2) | each run has its own clone, seeded before it starts. The cache is never mounted. Existing caches are moved aside and re-cloned from GitHub (D2) |
| Files in its worktree | runs `safe-worktree-remove`, which runs `git status` (fsmonitor fires) (T3) | deletes the run directory without running git in it |
| Refs and replace objects | reads `CLAUDE.md` at `origin/HEAD` (T4). feat-48 read the allowlist from refs (T8) | reads both through `gh api` at a sha (D4) |
| Anything `HOME` reaches: `~/.config/gh`, `~/.ssh`, `~/.claude*` (agent memory), `~/.profile`, `$TEAM_STATE_DIR` | nothing to check: the run already holds those credentials. It can apply `ready` or post an answer as the owner, which passes the label-actor check (T15, T17, T18) | the run has a throwaway `HOME` and sees none of these (D1) |
| `.claude/settings.local.json`, `.mcp.json`, `package.json` scripts | the owner's user hooks run them unsandboxed. The reviewer pass and resumes load the project settings (T13, T14) | host passes take no setting sources. The reviewer gets the diff on stdin with no tools. Engineer runs take no setting sources inside the runner (D6) |
| `/out` entries: symlinks, FIFOs, hardlinks, oversized files | n/a: today the run directory is shared and the host reads it by name (`result.json`) | the host reads `/out` only after the run's process tree is gone, with no-follow, regular-file-only, link-count-1 and size-capped copies (D3) |
| Host inputs: `issue.md`, `answer.md`, `comments.md`, `checks.md` | written by the host into the run-writable run directory | written into a fresh host-owned `/in`, mounted read-only (D3) |
| Commits on its branch, including `.github/workflows`, `CODEOWNERS` and `.claude/` | the run pushes them itself. A workflow with `on: push` runs with repo secrets on the owner's self-hosted runners | the host pushes only after its checks pass. Changes to CI and agent-config paths route to `needs-human` (D3) |
| Commit messages, authors and secrets in commits | the owner's commit hooks (gitleaks, commit-msg, block-secrets) run in the run's process, which can bypass them | the host runs gitleaks and the commit-msg rules over `base..team/<key>`, and checks author and committer, before pushing (D3) |
| PR title, body and result strings | the run opens the PR with its own text. `reason` is posted unneutralised (T16) | the host sets the title and body from neutralised text and adds its own `Fixes #n` (D3) |
| Network | the owner's full network | CONNECT to port 443 on allowlisted package registries only. `github.com`, `api.github.com`, gists and `*.githubusercontent.com` are denied. The Claude API is reached only through a host forwarder (D1) |
| Proxy log lines | n/a | treated as untrusted text: cleaned and fenced before any model or comment use (D1) |
| Role `env` values and `mcp_servers` config | passed through | declared crossings (see below). Credential-looking names are refused |
| A full temp directory | here-string hooks fail open (#108) | an escape case covers it |

**Declared crossings into a run.** These go in on purpose, and are the only things that do:
- The seeded clone at the base sha.
- `/in` (fenced issue text, approved comments, later CI results).
- `/run-config` (read-only): the settings file, the agent card, the hook scripts it names, and the declared skills.
- Role `env` names, validated: a name that looks like a credential (`*TOKEN*`, `*KEY*`, `*SECRET*`, `*PASSWORD*`, `*_PAT`) is refused at config load.
- Role `mcp_servers`. These run inside the runner. Their `env` entries follow the same refusal, and their `command` must resolve to a binary under the read-only binds.
- With the OAuth fallback only (Open question 3): the Claude OAuth token.

## Goals / Non-Goals

Goals:
- Remove the class at the architecture level, so a reviewer checks a short list of crossings instead of every file read.
- Work on the WSL laptop now, with no `sudo`, and move to an always-on Linux dev VM with a container per run.
- One runner and a few primitives that every script must use.
- A CI suite that fails when any crossing regresses.

Non-goals are listed in the proposal.

## Alternatives

Ranked by how much of the class each one removes. Architecture beats checks, and checks beat prose.

| Option | Removes the class? | Trade-offs | Verdict |
|---|---|---|---|
| A. Keep patching per finding (status quo) | No | About 12 review rounds in one day. The inventory still finds open paths on `main` | Rejected |
| B. Hardened host git (`-c core.fsmonitor=false`, `core.hooksPath=/dev/null`, `GIT_NO_REPLACE_OBJECTS`, `safe.directory`) while host git still runs in agent-writable trees | Partly. It is a denylist | Many config keys run programs. `safe.directory` checks only ownership, so a same-uid writer passes. New classes keep arriving (GitSpawn, Sep 2026) | Rejected as the boundary. Kept small as `team_git_trusted` |
| C. Claude Code's Bash sandbox as the boundary (PR #92) | No | Its docs say it is not a security boundary. Read, Edit, Write, hooks and MCP run outside it. `gh` credentials and env vars are not hidden. It fails open unless configured | Rejected as the boundary. Kept as an inner layer |
| D. macOS `sandbox-exec` | No | Reads are allowed by default, and the keychain is reachable through `mach-lookup` | Rejected. On macOS, use a Podman machine VM later, or block |
| E. MicroVM per run (Firecracker, Vercel Sandbox, E2B, Modal) | Yes, plus kernel isolation | Needs the `kvm` group (that needs `sudo`) or cloud credentials on the host | Deferred. The runner is pluggable |
| F. Rootful Docker | Yes, for the run | Docker here has a root `dockerd`, so the `docker` group is root-equivalent | Rejected |
| **G. Credential-free bubblewrap runner + `/in` and `/out` hand-back + host push + trusted reads by sha (chosen)** | Yes | The engineer loses push and `gh`, so the host owns push, PR creation and the owner's commit rules. No seccomp in the first cut. Podman is added on the dev VM | **Chosen** |

The ideas from the brief, as evaluated:
1. Shared primitives: adopted. They are `team_run_isolated`, `team_read_trusted`, `team_git_seed`, `team_git_trusted`, `team_out_copy` and `team_handback_accept`.
2. Escape suite in CI: adopted, plus a registry test for `claude -p` call sites.
3. Threat-model section: adopted as a proposal rule in `openspec/config.yaml`. A feat-55 plan-check finding is an optional follow-up.
4. Librarian lessons: seeded, each naming its enforcing test. This is the lowest rank.
5. A container or microVM with no host credentials: bubblewrap now, Podman on the dev VM, microVM if ever asked.

## Decisions

### D1. One runner (`team_run_isolated`), bubblewrap first

`bin/team-run-isolated` starts every engineer-class run: `eng`, roles such as `designer`, and the feat-52 `mechanic`. The config key `runner` takes `auto` or `bwrap` now; `podman` arrives with the dev VM. `auto` means `bwrap` when `bwrap`, `socat` and `prlimit` are on the PATH and a probe run succeeds. Otherwise the run ends `blocked` with `no isolated runner: <missing>`, before anything is seeded. There is no unsandboxed fallback, and none on macOS. PR #92's `allow_unsandboxed_checks` is dropped.

The view inside the run:
- `/work` is the run's own clone (writable).
- `/out` is writable and empty at the start of a new run.
- `/in` is read-only and host-written fresh before every start and resume.
- `/run-config` is read-only. It holds the settings file, the agent card, the declared skills, and copies of every hook script the settings name (`team-context-budget.sh` and the `team-lib.sh` it sources). The settings point at those copies, never at `~/.claude/hooks`.
- System and toolchain prefixes are bound read-only and narrowly: `/usr`, a minimal `/etc` set (`resolv.conf` excluded, `passwd`, `group`, `ssl/certs`), `/bin`, `/lib*`, the Homebrew prefix if used, and the resolved install directory of the `claude` binary. The owner's `$HOME` is never bound, nor any path under it.
- `HOME` and `/tmp` are size-capped tmpfs mounts (`--size`).
- The environment is built from empty: `PATH`, locale, `TERM`, `HOME`, `TMPDIR`, `ANTHROPIC_BASE_URL` (or the OAuth token on the fallback), the proxy variables, and the validated role `env` names.
- No `GH_TOKEN`, `GITHUB_TOKEN`, `SSH_AUTH_SOCK`, container socket, `$TEAM_STATE_DIR` or clone cache is visible.

bubblewrap flags: `--unshare-all --die-with-parent --new-session --unshare-pid` (so the whole tree dies with it), `--cap-drop ALL`, and the binds above. The bwrap call is wrapped in `prlimit --nproc --as --fsize --nofile`, with values from `runner_limits`. After the run, the host checks the size of the run directory against `runner_max_disk_mb` before reading `/out`.

seccomp was considered. A filter needs a compiled BPF program, and the maintained sources (Anthropic's `sandbox-runtime`, libseccomp) are not installable without new dependencies. The first cut ships without one, as an accepted risk (see Risks). Podman's default seccomp profile is the hardening step on the dev VM.

**Network.** `--unshare-all` drops the network. `socat` inside the run bridges two loopback ports to two host Unix sockets:
- **Proxy:** the host runs an allowlisting HTTP CONNECT proxy. It allows CONNECT only to port 443, and only to the configured package registries (npm, PyPI, the Go proxy, crates, plus `eng_sandbox_domains`). It always denies `github.com`, `api.github.com`, `gist.github.com`, `*.githubusercontent.com` and `api.anthropic.com`. For a private repo the allowlist is the package registries only. Anything a run needs from GitHub (issue, comments, CI results, other repos' files) is prefetched by the host into `/in`. A dependency fetched from GitHub over git fails, and the run reports `blocked` with the denial.
- **Claude forwarder:** a host plain-HTTP forwarder. The run sets `ANTHROPIC_BASE_URL=http://127.0.0.1:<port>`. The forwarder accepts only the Messages API paths, adds `x-api-key` from a dedicated spend-capped `ANTHROPIC_API_KEY` in the host's environment, and forwards to `api.anthropic.com` over TLS. The run holds no Claude credential. The fallback is the OAuth token passed into the run, with `api.anthropic.com` added to the proxy allowlist. It is documented, off by default, and Open question 3.
- If either socket is not answering, the run is `blocked` with `runner proxy unavailable`.
- Proxy and forwarder log lines are untrusted text. Before any model input or GitHub comment uses them, they are stripped of control characters, neutralised and fenced.

Claude Code's own Bash sandbox (PR #92's settings) stays on inside the run as a second layer.

### D2. Own clone per run, seeded before it starts; caches re-seeded once

- `team_git_seed <repo> <sha> <dest>` is the only helper that may run before a run starts, and only on an empty `<dest>` that is not yet mounted. It runs `git clone --no-local --no-hardlinks --no-checkout` from the host-only cache, with `protocol.file.allow=always` scoped to that one command. It then checks out `<sha>` and sets `user.name` and `user.email` to the configured `team_identity`.
- After the run starts, `team_git_trusted` refuses any path under the run root. The host never runs git, or anything that reads repository config, in `/work` again.
- Resumes mount the same `/work`.
- `--gc` deletes run directories without running git in them.
- **Migration (B1).** Every existing cache and worktree may already be tainted. The group that lands D2 starts by moving every directory under `$TEAM_STATE_DIR/repos` and every engineer worktree to `$TEAM_STATE_DIR/quarantine/<date>/` with a plain move, then re-clones each cache from GitHub. No git command runs in the old caches or worktrees.
- Runs whose worktree was quarantined are concluded `superseded`. Their issues are re-run fresh, in a new run directory, from the approved text in the run record (the claim is kept). They are never resumed or pruned.
- The quarantine is deleted by the owner, or by `--gc` after 14 days, without git.

### D3. Hand-back through `/out`, and the host pushes

**Inputs.** Before each start or resume, the host creates `/in` fresh in host-owned state, writes the fenced inputs, and mounts it read-only. The host never writes into `/out` or `/work`.

**Copy-out.** `team_out_copy <name> <cap>` runs only after the run's process tree has exited (bwrap with `--unshare-pid --die-with-parent`, plus the runner's wait). For each expected name in `/out` it checks, without following links, that the entry is a regular file with link count 1 and size at most the cap. It copies the file into host scratch with a read bounded at cap+1 bytes, and validates only the copy.
- Symlinks, FIFOs, sockets, devices, directories, hardlinked files and oversized files are each refused, with the reason.
- `/out` names other than the expected ones are ignored and logged.

**`result.json`.** Accepted only as one JSON object with:
- `status` in `pr`, `handoff`, `question` or `blocked`;
- only that status's keys: `title` and `summary` for `pr`, `question` for `question`, `reason` for `blocked`;
- bounded strings without the fence token.

Any text the host posts is neutralised, with the same function used for chief answers.

**Bundle.** The run makes it with `git bundle create /out/branch.bundle refs/heads/team/<key> ^<base>`; the agent card gives the exact command. For `pr`, the host creates a fresh scratch clone from the cache. The scratch clone is host-owned and never mounted. In it the host runs `team_git_trusted bundle verify` and fetches the bundle with `transfer.fsckObjects` and `fetch.fsckObjects` and no submodule recursion. It refuses the bundle when:
- it holds any ref other than `refs/heads/team/<key>`;
- its history lacks the base;
- it exceeds `handback_max_mb`;
- an object fails fsck.

**Host checks before push**, over `base..team/<key>` in the scratch clone:
1. **CI and agent-config paths → `needs-human`.** A change under `.github/`, `.gitlab-ci.yml`, `.circleci/`, `.buildkite/`, `Jenkinsfile`, `azure-pipelines.yml`, `CODEOWNERS` (any location), `.claude/`, `.mcp.json` or `.pre-commit-config.yaml` is not pushed. The run concludes `blocked` with `needs-human: change to <path>`. The bundle is kept, and the comment lists the paths. A role may opt in with `allow_ci_paths: true`.
   - Why not push to a fork: a fork per repo is extra state, and merging from a fork changes the review and merge flow. `pull_request_target` and `workflow_run` workflows still run with secrets for fork PRs. Self-hosted runners on fork PRs are a known risk class. Holding the change for the owner matches Copilot's rule that workflows wait for a write-access human.
2. **Secrets.** `gitleaks git --log-opts=<base>..team/<key> --redact` with the host's trusted config. A finding refuses the push and is never quoted.
3. **Commit messages.** Every message is checked against the owner's commit-msg rules (the same script the commit-msg hook runs, invoked on each message as a file): the format, no emoji, and no Claude co-author trailer.
4. **Identity.** Every commit's author and committer must equal `team_identity`. Otherwise the bundle is refused with `foreign author`.
5. **Autonomy dial and push guard.** The host applies the owner's dial and the push-guard rules (no push to the default branch; there is no force anyway). The run no longer loads them.

**Push.** The scratch clone's remote is set by the host to `https://github.com/<repo>.git`. The push runs under `team_git_trusted`, which keeps `GIT_CONFIG_GLOBAL=/dev/null`. It passes `-c credential.https://github.com.helper=` (clearing helpers) and then `-c 'credential.https://github.com.helper=!gh auth git-credential'` on that one command. That is a command-line-scope helper the host chose, so the token never appears in argv or in a config file. The push is plain, with no force, to `refs/heads/team/<key>`.

**PR.** `gh pr create --head team/<key> --title <neutralised title> --body-file <host-built body>`. The host-built body is the neutralised `pr-body.md`, then the host's `Fixes #<n>` line, then the screenshot images. It must contain `## Lessons` before neutralisation.

**Screenshot proof (a new crossing).** For screenshot roles, `/out/proof/` may hold up to `proof_max_files` (default 6) PNG files. Each passes `team_out_copy`, a PNG magic-byte check and `proof_max_kb`. The host commits them, in its scratch clone, to a host-made orphan ref `team-proof/<key>` with `team_identity`. It pushes that ref and puts the image markdown, pointing at those blobs, in the `## Proof` section it builds. feat-50's renderer check then runs on the host-built body.

### D4. Trusted reads by sha

`team_read_trusted <repo> <path> [<sha>]` resolves the default branch head through `gh api`, or uses a recorded sha. It reads `repos/<repo>/contents/<path>?ref=<sha>` and fails on any API error, with no local fallback. A missing file is reported as such. Callers:
- feat-48's `.claude/team.json`;
- the chief-answer `CLAUDE.md`;
- the base sha for `team_git_seed`;
- the content the host prefetches into `/in`.

### D5. Small hardened host git

`team_git_trusted` sets `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_NO_REPLACE_OBJECTS=1` and `GIT_TERMINAL_PROMPT=0`. It passes `-c core.hooksPath=/dev/null -c core.fsmonitor=false -c protocol.file.allow=never`. It refuses a target under the run root, or one whose `.git` is a file or symlink. That is all. D2 and D3 carry the safety; this is defence in depth for the host-owned cache, scratch clones and config repo.

### D6. Setting sources, per kind of pass

- **Host passes** (reviewer, chief-answer, librarian, miner) take `--setting-sources ""`, a script-written `--settings` and `--agents` from the installed card.
- **Reviewer.** It gets the PR diff, fetched by the host from GitHub, fenced on stdin, with `--tools ""`. `--add-dir $io` is dropped, and its cwd is an empty scratch directory.
- **Any pass that keeps Read, Grep or Glob** must carry feat-51's confinement: a scratch copy as cwd, `blockReadsOutsideWorkingDirectories`, `disableAllHooks`, and denies for the home directory and system paths.
- **Engineer runs** keep the owner's user settings until the runner group, because those settings carry the guard hooks and push-main denies while the engineer still holds credentials. In group 4, the guard hooks (`autonomy-gate`, `gate-self-merge`, `block-secrets`) and the push deny rules are copied into the script-written `--settings`, so they no longer depend on user settings. In group 5, engineer runs switch to `--setting-sources ""` inside the runner.
- A role's skills come only from its declared `skills` list, mounted read-only.
- **Registry test.** `tests/escape_registry_test.sh` lists every `claude -p` in `bin/`. It accepts a call site only if it:
  - goes through `team_run_isolated`; or
  - passes `--tools ""` literally (no-tool); or
  - is a registered confined pass carrying the feat-51 set.

  A pass with `Read` is never counted as no-tool.

### D7. The librarian works on a copy

The librarian model runs on a scratch copy of `lessons/` with no `.git`, under the D6 confinement. The script copies back only validated `lessons/*.md` regular files, through `team_out_copy` rules, and commits with `team_git_trusted`.

### D8. Escape suite

`tests/escape_*_test.sh` run the real host code paths against a fake `claude` that plants one escape per case. The host paths are: tick, seed, hand-back, copy-out, push checks, resume, gc, migration, librarian and chief-answer input. Each case asserts that a canary never ran and that nothing planted was trusted. The cases are listed in [`research.md`](research.md#escape-cases).
- Cases needing a working `bwrap` (credential reads, mounts, network, TIOCSTI, limits) run on `ubuntu-latest` when bwrap works there. Otherwise they print `skip (no bwrap)`, never `ok`.
- The macOS job runs only the host-side cases.

### D9. Threat model rule

`openspec/config.yaml` gains a proposal rule: a change that alters what a model run can write, or what a team script reads back from a run, includes a `## Threat model` section with both columns. The reviewer and the chief see it at plan time. A mechanical finding in feat-55's `team_plan_check` is an optional follow-up, once feat-55 lands.

### D10. Seeded lessons

`examples/team/lessons/trust-boundary-*.md` holds one lesson per class. The classes are: git config and hooks; worktree shared config; refs and replace; user settings in model passes; local markdown parsers; here-strings and temp files; credentials in a run; files read by name from a run directory; CI paths in a pushed branch. Each lesson names its enforcing test and carries `last_verified`.

## Migration from today's scripts (reordered)

Each group is test-first and about 500 changed lines or fewer:
1. **Primitives:** `team_read_trusted`, `team_git_trusted` (D5), `team_git_seed`, `team_out_copy`. The chief-answer `CLAUDE.md` read switches to D4.
2. **Host-pass settings and reviewer confinement:** D6 for reviewer, chief-answer, librarian and miner (not engineers); the reviewer on stdin with `--tools ""`; the registry test.
3. **Own clone and cache re-seed:** D2, including quarantine, re-clone and superseded runs.
4. **Hand-back with host checks:** D3 (`/in`, `/out` copy-out, bundle, CI paths, gitleaks, commit-msg, identity, dial, push, PR, screenshots). The guard hooks and deny rules move into the engineer's script-written settings. `eng.md` and the role cards stop pushing. `DEFAULT_TOOLS` drops the `gh` entries.
5. **bwrap runner** (land right after 4): D1 in two PRs.
   - 5a: runner, mounts, limits, engineer `--setting-sources ""`.
   - 5b: proxy policy and Claude forwarder.

   **From 5b on, a run holds no credentials. This is the first point where the boundary exists.**
6. **Librarian on a copy:** D7.
7. **Roles and mechanic** on the runner, with skills mounting. PR #104's `sandboxed()` is removed.
8. **Threat-model rule and lessons:** D9, D10, and the #108 temp-file escape case.
9. **Later, separate change:** a Podman backend on the dev VM. Optionally, the feat-55 plan-check finding.

Open PRs:
- **#88 (feat-48 permissions).** Keep `.claude/team.json`, its validator and `env -i`. Read the file through `team_read_trusted` at the resolved sha. Drop the refs fallback and the git-config baseline under `$TEAM_STATE_DIR`. After group 3 nothing a run writes reaches a host git config. Its `env` validation becomes D1's credential-name refusal.
- **#92 (feat-48 sandbox).** The Claude Code sandbox settings stay as an inner layer.
  - Drop `allow_unsandboxed_checks`.
  - Drop the macOS `sandbox-exec` profile, since seatbelt is rejected.
  - The shared-`.git` write rules go with group 3.
  - The gate sandbox must stop binding the host `/tmp` (T19).
  - It does not hide `~/.config/gh`, so it does not close T15. Only group 5 does.
- **#104 (feat-52 mechanic).** `sandboxed()` is replaced by `team_run_isolated` in group 7, with a bundle hand-back. Until then, its host git and `scripts/` calls must not run in a directory its sandboxed tests wrote: run tests on a copy, or hold the merge.

## Mapping to the always-on dev VM

- The dispatcher, state directory, cache, proxy and forwarder run on the VM under the owner's user, with systemd user timers.
- The bwrap runner works there unchanged.
- Group 9 adds `runner: podman` (rootless, default seccomp, cgroup limits). That is the plan's "container per run" level.
- A microVM backend stays the optional third level.
- The host trusts only GitHub by sha and `/out`. A verifier container (feat-53) uses the same runner, with a preview-bypass token as its only declared crossing.

## Risks / Trade-offs

- **No seccomp under bwrap.** A kernel exploit, or syscalls such as `ptrace` or `keyctl` within the namespace, are not filtered. Accepted for the laptop. Podman on the dev VM closes it.
- **Existing `on: push` workflows still run the run's code** (its tests) with whatever secrets those workflows expose. This is the same as a collaborator's branch. CI-path changes are held, but the owner should keep self-hosted runner secrets out of `on: push` jobs.
- **Package registries are exfiltration channels** for repo content: a run could publish a package with a stolen key it does not have, or encode data in requests. Private repos are limited to registries, and the run holds no credentials to publish with.
- **Engineers lose the GitHub feedback loop.** The host prefetches CI results and review comments into `/in` on resume (feat-53 fix rounds).
- **Re-seeding clones costs time** on first run per repo after group 3, and per-run clones cost disk. `--no-local` clones from a local cache are fast. Measure in group 3.

## Open questions

These need the owner:
1. **Runner.** Ship bwrap only now (no `sudo`; `bwrap` already works here, and `socat` and `prlimit` come from Homebrew or util-linux) and add Podman when the dev VM exists. Confirm?
2. **Private repos.** Runs get no `github.com` egress at all, and private repos get package registries only. The host prefetches everything else into `/in`. Confirm, or name hosts to allow?
3. **Claude credential.** Recommended: a dedicated spend-capped `ANTHROPIC_API_KEY` held by the host forwarder, so the run holds nothing. The alternative is the OAuth token inside the run, with `api.anthropic.com` allowed: today's exposure, and an exfiltration path. Which?
4. **CI-path changes from runs.** Recommended: route them to `needs-human`, with the bundle kept and the owner pushing by hand. The alternative is pushing those branches to a fork. Which?
