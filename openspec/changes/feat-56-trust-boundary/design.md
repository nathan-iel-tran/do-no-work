## Context

The team scripts run untrusted model processes. Each one reads text anyone can write: issue bodies, PR comments, repo files, dependencies. The engineer roles also run code from the repo they build (`npm`, `npx`, `make`, tests). Today that process runs as the owner's uid, with the owner's `HOME`, `gh` login and ssh keys. It writes inside a linked worktree of a clone cache that the host's own git commands use later. Every review round on feat-48, feat-50, feat-51 and feat-52 found a new path from "the model wrote X" to "the host trusted X". This change sets the boundary once.

Evidence: [`research.md`](research.md) holds the trust-point inventory (T1 to T20), the escape cases, sourced facts, user-supplied facts and inference.

**Boundary statement.** A model run is untrusted from the moment it starts. The host means the dispatcher and the other `team-*` scripts. It holds `gh`, the Claude credential and the state directory. It trusts exactly three things:

1. GitHub, read through `gh api` at a commit sha the host resolved itself.
2. Its own files, in directories no run can write.
3. A run's hand-back from `/out`: one git bundle, one `result.json`, one `pr-body.md` and optional PNG screenshots. The host copies each one out without following links, then validates the copy as untrusted data. The host never executes any of it, and never runs git in a directory a run could write.

**Nothing in this change is a boundary until group 5d lands.** Before that, the engineer is still the owner's uid, unsandboxed, with the owner's credentials. Groups 1 to 4 close specific host-side paths: trusted reads, own clones, host-side push checks. They do not stop a hostile run that holds the owner's `gh` token. The landing order is 1, 2, 3, 4a, 4b, 4c, 4d, 5a, 5b, 6, 5c, 5d, 5e, 7, 8. Group 6 (the librarian on a confined copy) lands before 5c. From 5d on, in forwarder mode, `eng` runs hold no real credential and the librarian is confined. Other roles (`designer`, `mechanic`, any configured role) are blocked with `role <name> is not on the runner yet` until group 7. So from 5d no model run with tools runs outside the runner or the feat-51 confinement.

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
| Network | the owner's full network | CONNECT to port 443 on allowlisted package registries only. Everything in the hard-deny set (`github.com`, `githubusercontent.com` and `ghcr.io`, each with all subdomains, plus `api.anthropic.com` outside token mode) is denied. The Claude API is reached only through a host forwarder that swaps a dummy token for the owner's plan token (D1) |
| Proxy log lines | n/a | treated as untrusted text: cleaned and fenced before any model or comment use (D1) |
| Role `env` values and `mcp_servers` config | passed through | declared crossings (see below). Credential-looking names are refused |
| A full temp directory | here-string hooks fail open (#108) | an escape case covers it |

**Declared crossings into a run.** These go in on purpose, and are the only things that do:
- The seeded clone at the base sha.
- `/in` (fenced issue text, approved comments, later CI results).
- `/run-config` (read-only): the settings file, the agent card, the hook scripts it names, and the declared skills.
- Role `env` names, validated: a name that looks like a credential (`*TOKEN*`, `*KEY*`, `*SECRET*`, `*PASSWORD*`, `*_PAT`) is refused at config load.
- Role `mcp_servers`. These run inside the runner, from group 7. Their `env` entries follow the same refusal. From group 7, a `command` that does not resolve under the read-only binds blocks that role's runs with the reason; it does not fail config load for every run.
- In token mode only (the fallback in D1): the owner's plan OAuth token.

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
| C. Claude Code's Bash sandbox as the boundary (PR #92) | No | Its docs say it is not a security boundary. Read, Edit, Write, hooks and MCP run outside it. `gh` credentials and env vars are not hidden. It fails open unless configured | Rejected as the boundary. Used only until the runner lands, never nested inside it |
| D. macOS `sandbox-exec` | No | Reads are allowed by default, and the keychain is reachable through `mach-lookup` | Rejected. macOS engineer runs are blocked until a Podman-machine backend exists |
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

`bin/team-run-isolated` starts every engineer-class run: `eng`, roles such as `designer`, and the feat-52 `mechanic`. The config key `runner` takes `off`, `auto` or `bwrap`. `podman` arrives with the dev VM. The default is `off` (today's unsandboxed path) until group 5d. Under `--unshare-all` a run has no network, so it cannot reach Claude before 5d wires up 5c's proxy and forwarder, and there is no interim shared-network mode. Before 5d, `auto` and `bwrap` are for tests only. Group 5d makes `auto` the default and turns `off` into a deprecated value: config load still succeeds with a deprecation line, host passes run as before, and engineer runs end `blocked` with `runner off is no longer supported`. Group 5d also re-runs the cache quarantine and re-seed (D2), because caches stay writable by unsandboxed engineers until then. While the runner is on and before group 7, any non-`eng` role is blocked with `role <name> is not on the runner yet`, and `team-mechanic` refuses to start (`mechanic is not on the runner yet`). `auto` means `bwrap` when all of these hold: `bwrap` and `socat` are on the PATH; `systemd-run --user` can start a scope with the `pids` and `memory` controllers delegated; Node 22.12+ is present for the proxy and forwarder; and a probe run succeeds. Otherwise the run ends `blocked` with `no isolated runner: <missing>`, before anything is seeded. Once the runner is on, there is no unsandboxed fallback. **On macOS no engineer run can start** until a later change adds a Podman-machine backend. The run ends `blocked`, and `dnw-doctor` prints `engineer runs need Linux with bwrap; macOS waits for the Podman backend`. A host scheduled by cron without a systemd user manager is blocked the same way. PR #92's `allow_unsandboxed_checks` is dropped.

The view inside the run:
- `/work` is the run's own clone (writable).
- `/out` is writable and empty at the start of a new run.
- `/in` is read-only and host-written fresh before every start and resume.
- `/run-config` is read-only. It holds the settings file, the agent card, the declared skills, and copies of every hook script the settings name (`team-context-budget.sh` and the `team-lib.sh` it sources). The settings point at those copies, never at `~/.claude/hooks`.
- System and toolchain prefixes are bound read-only and narrowly: `/usr`, a minimal `/etc` set (`resolv.conf` excluded, `passwd`, `group`, `ssl/certs`), `/bin`, `/lib*`, the Homebrew prefix if used, and the resolved install directory of the `claude` binary. The owner's `$HOME` is never bound, nor any path under it.
- `HOME` and `/tmp` are size-capped tmpfs mounts (`--size`).
- The environment is built from empty: `PATH`, locale, `TERM`, `HOME`, `TMPDIR`, `ANTHROPIC_BASE_URL` and a dummy `CLAUDE_CODE_OAUTH_TOKEN` (the real plan token only in token mode), the proxy variables, and the validated role `env` names.
- No `GH_TOKEN`, `GITHUB_TOKEN`, `SSH_AUTH_SOCK`, container socket, `$TEAM_STATE_DIR` or clone cache is visible.

bubblewrap flags: `--unshare-all --die-with-parent --new-session --unshare-pid` (so the whole tree dies with it), `--cap-drop ALL`, and the binds above. The bwrap call runs inside `systemd-run --user --scope -p TasksMax=<n> -p MemoryMax=<m>` (a cgroup, so the limits count only the run's processes, not the owner's uid), wrapped in `prlimit --fsize --nofile`. `RLIMIT_NPROC` and `RLIMIT_AS` are not used: the first counts every process of the uid, and the second breaks Node's large virtual reservations. Values come from `runner_limits`.

The host names a limit only where it can see one:
- a scope `Result` of `oom-kill` is `failed: memory limit`;
- exit by `SIGXFSZ` is `failed: file size limit`;
- a run directory over `runner_max_disk_mb`, checked before reading `/out`, is `failed: disk limit`.

A task-limit hit shows inside the run as failed forks. The host's evidence is that it stays responsive and the run ends on its own terms.

seccomp was considered. A filter needs a compiled BPF program, and the maintained sources (Anthropic's `sandbox-runtime`, libseccomp) are not installable without new dependencies. The first cut ships without one, as an accepted risk (see Risks). Podman's default seccomp profile is the hardening step on the dev VM.

**Network.** `--unshare-all` drops the network. `socat` inside the run bridges two loopback ports to two host Unix sockets:
- **Proxy:** the host runs an allowlisting HTTP CONNECT proxy. It allows CONNECT only to port 443, and only to the configured package registries (npm, PyPI, the Go proxy, crates, plus `eng_sandbox_domains`). It always denies the hard-deny set (`github.com`, `githubusercontent.com` and `ghcr.io`, each with all subdomains, plus `api.anthropic.com` outside token mode). When the repo is not public, or its visibility cannot be read, the allowlist is the package registries only. Anything a run needs from GitHub (issue, comments, CI results, other repos' files) is prefetched by the host into `/in`. A dependency fetched from GitHub over git fails, and the run reports `blocked` with the denial.
- **Claude forwarder (owner decision 3).** The owner uses a Claude subscription plan, so there is no API key. The run gets `ANTHROPIC_BASE_URL=http://127.0.0.1:<port>` and a dummy `CLAUDE_CODE_OAUTH_TOKEN` value. The host forwarder is plain HTTP on a Unix socket. It accepts only the Messages API paths, replaces the `Authorization` header with the owner's plan token (`CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token`, already in the timers' environment), and forwards to `api.anthropic.com` over TLS. The run holds no real Claude credential. This is called **forwarder mode**.
  - **Spike first.** Group 5c starts with a spike test: a real `claude -p` with a plan login, run under bwrap through the forwarder with a dummy token, completes one turn. The spike is run by the owner on the host. CI cannot hold the token.
  - **Fallback (token mode).** If the spike fails, or a later Claude Code release breaks forwarder mode, the plan token goes into the run's environment, and the proxy adds `api.anthropic.com` to the allowlist. All other egress stays locked down. Mode is the config key `claude_credential` (`forwarder` or `token`). There is no automatic switch between them. A failed forwarder call is `blocked` with the forwarder's error.
  - **Owner notice.** On the first tick after the mode changes, and once a day while `token` is active, the dispatcher DMs the owner which mode is active. `team-status` shows it on every call.
  - **Revoke and reissue.** If a run may have leaked the token (token mode), or the token is old:
    1. Revoke the token in the Claude account's settings.
    2. Run `claude setup-token` on the host.
    3. Put the new value in the timers' login environment (`CLAUDE_CODE_OAUTH_TOKEN`).
    4. Run `team-dispatch --dry-run` to confirm.

    `docs/team.md` carries these steps. Nothing in a run or a script ever calls `claude setup-token` or reads `pass`.
- If either socket is not answering, the run is `blocked` with `runner proxy unavailable`.
- Proxy and forwarder log lines are untrusted text. Before any model input or GitHub comment uses them, they are stripped of control characters, neutralised and fenced.

Claude Code's own Bash sandbox (PR #92's settings) is not used inside the runner. It would need nested user namespaces under `--cap-drop ALL`, and an inner sandbox that fails to start is worse than none. The run's settings set `sandbox.enabled: false` explicitly. The runner is the only layer.

**Proxy and forwarder implementation.** Both are host-side Node 22.12+ scripts that use only the standard library (`node:http`, `node:net`, `node:tls`), with no npm packages. They live in a new `runner/` directory installed to `~/.local/share/do-no-work/runner`, with `node:test` suites, as `drive/` does. The owner allowed Node for these two programs (owner decision 5). Group 5c changes the stack rule in `openspec/config.yaml` to "Node: drive/ and the runner's proxy and forwarder only". Bash cannot hold a CONNECT allowlist or a TLS upstream. Each run gets its own proxy and forwarder sockets. They start with the run and close when its scope ends.

**Proxy and forwarder detail** (what 5c's plan review checks):
- **Processes and sockets.** Each run starts one proxy and one forwarder. Each is one Node process, started by `team-run-isolated` before bwrap and stopped when the run's scope ends. They listen only on Unix sockets in a host-owned, mode-0700 directory: `runs/<key>/sock/proxy.sock` and `runs/<key>/sock/claude.sock`. Neither opens a TCP listener. Inside the run, `socat` bridges `127.0.0.1:3128` to the proxy socket and `127.0.0.1:8080` to the forwarder socket. Both sockets are bound into the run, and nothing else in `sock/` is.
- **Proxy policy.** It accepts only HTTP `CONNECT host:port`; any other method gets 405. It allows only port 443. The host is lower-cased, a trailing dot is stripped, and it must be a DNS name. IP literals and IDNA names that do not round-trip are refused. Matching is exact name or a configured `*.suffix`. The match is against the per-run allowlist: package registries plus `eng_sandbox_domains`, or registries only when the repo is not public or its visibility cannot be read. The hard denies are checked first and win over the allowlist. They form the hard-deny set (`github.com`, `githubusercontent.com` and `ghcr.io`, each with all subdomains, plus `api.anthropic.com` outside token mode); a name matches when it equals one of those names or ends with `.` plus one of them. Config load rejects an `eng_sandbox_domains` entry that matches a hard deny.
  - DNS: the proxy resolves the name once and checks every A and AAAA record. It refuses the request if any record is in `0.0.0.0/8`, unspecified, loopback (IPv4 and IPv6), NAT64 (`64:ff9b::/96`), 6to4 (`2002::/16`), RFC 1918 private, link-local (including the cloud metadata address), RFC 6598 carrier-grade NAT, IPv6 unique-local or link-local, an IPv4-mapped IPv6 form of any of those, or one of the host's own addresses. Node's `net.BlockList` holds these ranges. It then dials one of the checked IPs directly, never re-resolving, so a rebinding answer cannot reach the host or the LAN.
  - It pipes bytes both ways without reading the TLS stream.
- **Forwarder.**
  - It accepts plain HTTP only. `POST` is allowed to exactly `/v1/messages` or `/v1/messages/count_tokens`, each with no query string or with exactly `?beta=true` (Claude Code sends that), compared byte for byte: no other query, no `//`, no `.` or `..` segments and no percent-encoding. The body may be at most `forwarder_max_body_mb` (default 32; 413 past it). The spike also sends one request of about 20 MB and records whether it passes. Any other method or path gets 404.
  - It parses the JSON body, rejects it (400) if any object has a duplicate key, checks `model` against `forwarder_models` (403 otherwise), and forwards the re-serialised body, so upstream sees exactly the model that was checked.
  - **No server-side egress.** The body's `tools` may hold only client tools (objects with `name`, `description` and `input_schema`, and no `type`, or `type: "custom"`). Any server tool (a `type` such as `web_fetch_*`, `web_search_*`, `code_execution_*`, `bash_*`, `text_editor_*`, `computer_*`, or any other non-custom type) gets 403 `server tool refused`. So does a top-level `mcp_servers` or `container` key, and any top-level key outside the Messages field allowlist. The allowlist is `model`, `messages`, `system`, `max_tokens`, `metadata`, `stop_sequences`, `stream`, `temperature`, `top_p`, `top_k`, `tools`, `tool_choice` and `thinking`, plus any field the spike's recording shows Claude Code sends that is not a server-egress feature (for example `context_management`, if it only edits context). The forwarder also walks every content block in `system` and `messages`, at every nesting the API accepts (including `tool_result` content and `document` sources that hold content blocks). It refuses with 403 `url source refused` any block whose `source.type` is `url` (image, document or any other), or that otherwise names a URL for the API to fetch. Without these checks the API itself could fetch an attacker URL on the run's behalf, past the proxy.
  - `anthropic-beta` values are filtered to the allowlist `forwarder_betas` (default: the betas Claude Code needs, taken from the spike's recording mode, not assumed). Others are dropped, and a request that only works with a dropped beta fails upstream.
  - Outgoing headers are built from an allowlist: `content-type`, `accept`, `anthropic-version`, `anthropic-beta` (filtered as above), `user-agent` and `x-stainless-*` are copied. Everything else is dropped, including `Cookie`, `Forwarded`, `X-Forwarded-*`, `Authorization` and `x-api-key`. The forwarder then sets `Authorization: Bearer <plan token>` and `Host: api.anthropic.com` and forwards over TLS with certificate verification.
  - It streams the response back unchanged, including SSE.
  - It counts requests against `forwarder_max_requests` (429 past it). The count is kept in a host-owned file (`runs/<key>/forwarder.count`) that persists across resumes, so a resume loop cannot reset the cap. It is reset only when the issue is re-run from scratch.
  - It reads the plan token from its own environment at start. It never logs, echoes or returns the token. An upstream 401 is returned as is, and logged as `upstream 401: plan token rejected` so the owner knows to reissue.
- **Logging.** One JSON line per request goes to `runs/<key>/proxy.log` and `claude.log`, host-owned: time, decision, host or path, status and bytes. No bodies and no headers are logged. The lines are untrusted text: they are cleaned and fenced before use (D1).
- **Failure modes.**
  - Each fails closed: a crash, a bad config or an unreadable token exits non-zero before listening. The runner's health check then blocks the run with `runner proxy unavailable`.
  - Upstream errors and timeouts are returned to the run as 502 or 504 and logged. There are no retries.
  - The proxy has an idle timeout per connection and a cap on concurrent connections, so a run cannot exhaust the host.
- **Spike (5c.0).** The forwarder has a spike-only recording mode (`--record`). In it, the forwarder applies its path, header and URL-source checks but not the beta and field allowlists, and logs the `anthropic-beta` values, top-level body keys and tool `type` values of each request. It never logs bodies or tokens. Recording mode refuses to start unless `claude_credential` is unset and the runner is off, so it never runs in production. The owner runs the spike on the host:
  1. Start the forwarder with the plan token.
  2. Run `claude -p "reply ok"` under bwrap, with `CLAUDE_CODE_OAUTH_TOKEN=dummy` and `ANTHROPIC_BASE_URL=http://127.0.0.1:8080`.
  3. Expect one completed turn and a forwarder log line with status 200, from the real 5c forwarder with all its checks on. Run it in recording mode and record the paths, query strings, `anthropic-beta` values, top-level body keys and tool `type` values Claude Code sent. These set `forwarder_betas` and the Messages field allowlist. Then run one more turn with recording off and all allowlists on, to confirm the turn completes. A field Claude Code needs that is not a server-egress feature is added to the allowlist in 5c. A server tool is never added.
  4. Send one request with a body of about 20 MB through the forwarder, and record the status, to confirm or adjust `forwarder_max_body_mb`.

  If Claude Code refuses the dummy token before any request, or the plan token is rejected when presented this way, the spike fails. `claude_credential` then defaults to `token`, and the PR says so.

**Forwarder spend limits.** The forwarder allows only the models in `forwarder_models` (default: the role's configured model). It caps each run at `forwarder_max_requests` (default 400). Past the cap it answers 429 and logs `forwarder request cap`, and the run's eventual `blocked` names it.

### D2. Own clone per run, seeded before it starts; caches re-seeded once

- `team_git_seed <repo> <sha> <dest>` (and its `--scratch` variant, used only for host scratch clones in D3) is the only helper that may run before a run starts, and only on an empty `<dest>` that is not yet mounted. It runs `git clone --no-local --no-hardlinks --no-checkout` from the host-only cache, with `protocol.file.allow=always` scoped to that one command. It then checks out `<sha>`, sets `user.name` and `user.email` to the configured `team_identity`, and sets `remote.origin.url` to `https://github.com/<repo>.git`, so the run's `origin` is never the cache path. Engineers in groups 3 to 4b still push themselves, as today, and a push from `/work` can never write into the cache.
- After the run starts, `team_git_trusted` refuses any path under the run root. The host never runs git, or anything that reads repository config, in `/work` again.
- Resumes mount the same `/work`.
- `--gc` deletes run directories without running git in them. It first runs `chmod -R u+rwX` on the directory, because a run (same uid) can remove its own permissions. Neither step follows symlinks.
- **Migration (B1).** Every existing cache and worktree may already be tainted. The group that lands D2 starts by moving every directory under `$TEAM_STATE_DIR/repos` and every engineer worktree to `$TEAM_STATE_DIR/quarantine/<date>/` with a plain move, then re-clones each cache from GitHub. No git command runs in the old caches or worktrees.
- Runs whose worktree was quarantined are concluded `superseded`. Their issues are re-run fresh, in a new run directory, from the approved text in the run record (the claim is kept). They are never resumed or pruned.
- The quarantine is deleted by the owner, or by `--gc` after 14 days, without git.

### D3. Hand-back through `/out`, and the host pushes

**Paths before the runner.** In groups 3 and 4 there is no mount namespace. The prompt and the environment (`TEAM_IN`, `TEAM_OUT`, `TEAM_WORK`) give the host paths `runs/<key>/{in,out,work}`. The runner maps the same directories to `/in`, `/out` and `/work`, and sets the variables to those paths. Agent cards always use the variables, never literal `/in` or `/out`. Before 5d a run is the owner's uid and can write `in/`. The copy-out rules still apply, but no boundary is claimed.

**Inputs.** Before each start or resume, the host creates `/in` fresh in host-owned state, writes the fenced inputs, and mounts it read-only. The host never writes into `/out` or `/work`.

**Copy-out.** `team_out_copy <name> <cap>` runs only after the run's process tree has exited (bwrap with `--unshare-pid --die-with-parent`, plus the runner's wait). The expected names are:
- `result.json` (16 KB);
- `pr-body.md` (64 KB);
- `HANDOFF.md` (64 KB);
- `branch.bundle` (`handback_max_mb`);
- `proof/*.png`.

For each expected name in `/out` it checks, without following links, that the entry is a regular file with link count 1 and size at most the cap. It copies the file into host scratch with a read bounded at cap+1 bytes, and validates only the copy.
- Symlinks, FIFOs, sockets, devices, directories, hardlinked files and oversized files are each refused, with the reason.
- `/out` names other than the expected ones are ignored and logged.
- **`HANDOFF.md`** is required for `handoff` and `question`. Its host copy is kept in host-owned state (`runs/<key>/handoff.md`). It is fed to the chief-answer pass clipped and fenced, as today. On resume the host writes it into the fresh `/in` as `/in/HANDOFF.md`. The host never reads it back from `/out` of an earlier run.

**`result.json`.** Accepted only as one JSON object with:
- `status` in `pr`, `handoff`, `question` or `blocked`;
- only that status's keys: `title` and `summary` for `pr`, `question` for `question`, `reason` for `blocked`;
- bounded strings without the fence token.

Any text the host posts is neutralised, with the same function used for chief answers.

**Bundle.** The run makes it with `git bundle create /out/branch.bundle refs/heads/team/<key> ^<base>`; the agent card gives the exact command. For `pr`, the host creates a fresh scratch clone from the cache with `team_git_seed --scratch` (the same seed helper, writing into host scratch instead of a run directory, never mounted, no checkout). In it the host runs `team_git_trusted bundle verify` and fetches the bundle with `transfer.fsckObjects` and `fetch.fsckObjects` and no submodule recursion. It refuses the bundle when:
- it holds any ref other than `refs/heads/team/<key>`;
- its history lacks the base;
- it exceeds `handback_max_mb`;
- an object fails fsck.

**Host checks before push**, over `base..team/<key>` in the scratch clone:
1. **CI and agent-config paths → `needs-human`.** The changed paths come from `git diff --name-status --no-renames -z <base> team/<key>`, so a rename counts as a delete plus an add. Additions, modifications, deletions and type changes all count. A change touching any of these paths is held: `.github/`, `.devcontainer/`, `.husky/`, `.githooks/`, `lefthook.yml`, `.gitattributes`, `.gitleaks.toml`, a root `action.yml` or `action.yaml`, `.gitlab-ci.yml`, `.circleci/`, `.buildkite/`, `Jenkinsfile`, `azure-pipelines.yml`, `CODEOWNERS` (any location), `.claude/`, `.mcp.json` or `.pre-commit-config.yaml` is not pushed. The run concludes `blocked` with `needs-human: change to <path>`. The bundle is kept, and the comment lists the paths. A role may opt in with `allow_ci_paths: true`.
   - Why not push to a fork: a fork per repo is extra state, and merging from a fork changes the review and merge flow. `pull_request_target` and `workflow_run` workflows still run with secrets for fork PRs. Self-hosted runners on fork PRs are a known risk class. Holding the change for the owner matches Copilot's rule that workflows wait for a write-access human.
2. **Secrets.** `gitleaks git --log-opts=<base>..team/<key> --redact` with the host's trusted config. A finding refuses the push and is never quoted.
3. **Commit messages.** Every message is checked against the owner's commit-msg rules (the same script the commit-msg hook runs, invoked on each message as a file): the format, no emoji, and no Claude co-author trailer.
4. **Identity.** Every commit's author and committer must equal `team_identity`. Otherwise the bundle is refused with `foreign author`.
5. **Autonomy dial and push guard.** The host reads the dial file that `autonomy-toggle.sh` writes (`~/.claude/autonomy-level`). When it is at the level that blocks pushes, or the file is unreadable, nothing is pushed. The only refs ever pushed are `refs/heads/team/<key>` and, for screenshot roles, `refs/heads/team-proof/<key>`, plain, never the default branch. The hook files themselves are unchanged; the host reads the same state they read.

**Push.** The scratch clone's remote is set by the host to `https://github.com/<repo>.git`. The push runs under `team_git_trusted`, which keeps `GIT_CONFIG_GLOBAL=/dev/null`. It passes `-c credential.https://github.com.helper=` (clearing helpers) and then `-c 'credential.https://github.com.helper=!gh auth git-credential'` on that one command. That is a command-line-scope helper the host chose, so the token never appears in argv or in a config file. The push is plain, with no force, to `refs/heads/team/<key>`.

**PR.** `gh pr create --head team/<key> --title <neutralised title> --body-file <host-built body>`. The host-built body is the neutralised `pr-body.md`, then the host's `Fixes #<n>` line, then the screenshot images. It must contain `## Lessons` before neutralisation.

**Secret check on posted text.** Every text the host publishes from a run is checked before it leaves the host: the PR title, the PR body, `summary`, comments built from `reason`, `question` or proxy denials, the chief-answer comment (built from the run's `HANDOFF.md`), the full content of `<base>..team/<key>` (`git log -p` in the scratch clone), and the proof PNG bytes. Checked means a `gitleaks` scan of the text with `--redact`, plus a literal search for the active Claude token. In token mode the run holds that token, and the host would otherwise be the channel that publishes it. A hit refuses the post, ends the run `blocked` with `secret in run text` (never quoted), and DMs the owner to revoke and reissue the token (D1).

**Screenshot proof (a new crossing).** For screenshot roles, `/out/proof/` may hold up to `proof_max_files` (default 6) PNG files. Each passes `team_out_copy`, a PNG magic-byte check, `proof_max_kb` and a `gitleaks dir --redact` scan of the copies. The host commits them, in its scratch clone, to a host-made orphan branch `refs/heads/team-proof/<key>` with `team_identity`. It pushes that branch, the only other ref the host ever pushes, and puts the image markdown, pointing at those blobs, in the `## Proof` section it builds. feat-50's renderer check then runs on the host-built body.

### D4. Trusted reads by sha

`team_read_trusted <repo> <path> [<sha>]` resolves the default branch head through `gh api`, or uses a recorded sha. It reads `repos/<repo>/contents/<path>?ref=<sha>` and fails on any API error, with no local fallback. A missing file is reported as such. Callers:
- feat-48's `.claude/team.json`;
- the chief-answer `CLAUDE.md`;
- the base sha for `team_git_seed`;
- the content the host prefetches into `/in`.

### D5. Small hardened host git

`team_git_trusted` sets `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_NO_REPLACE_OBJECTS=1` and `GIT_TERMINAL_PROMPT=0`. It passes `-c core.hooksPath=/dev/null -c core.fsmonitor=false -c protocol.file.allow=never -c credential.helper= -c core.askPass=`. A command-line `-c` cannot switch off `include.path`, and a denylist misses keys that redirect a fetch (`url.*.insteadOf`, `http.proxy`, `remote.*.proxy`, `core.sshCommand`). So before running, it reads the target's local config with `git config --file <gitdir>/config --no-includes --name-only --list`, and it refuses, with `refusing git: unsafe local config <key>`, any key outside an allowlist: `core.repositoryformatversion`, `core.filemode`, `core.bare`, `core.logallrefupdates`, `core.ignorecase`, `core.precomposeunicode`, `core.symlinks`, `remote.origin.url` (only when equal to the repo's GitHub HTTPS URL, or for the private config repo its HTTPS or `git@github.com:` URL), `remote.origin.fetch`, `branch.*.remote`, `branch.*.merge`, `user.name` and `user.email`. Fetch, clone and push all authenticate the same way. The URL `https://github.com/<repo>.git` is given on the command line, never read from config. `-c 'credential.https://github.com.helper=!gh auth git-credential'` is added on that one command, after the helpers are cleared. The allowlist means no `url.*` rewrite can redirect that token. It refuses a target under the run root, or one whose `.git` is a file or symlink. That is all. D2 and D3 carry the safety; this is defence in depth for the host-owned cache, scratch clones and config repo.

### D6. Setting sources, per kind of pass

- **Host passes** (reviewer, chief-answer, librarian, miner) take `--setting-sources ""`, a script-written `--settings` and `--agents` from the installed card. `team-security` already does this. Chief-answer already has `--tools ""` and only gains `--setting-sources`.
- **Reviewer.** It gets the PR diff, fetched by the host from GitHub, fenced on stdin, with `--tools ""`. `--add-dir $io` is dropped, and its cwd is an empty scratch directory.
- **No-tool passes drop the card's `tools`.** A `tools` line in the `--agents` entry overrides `--tools ""` (checked against Claude Code 2.1.336: an agent with `tools: Read, Grep, Glob` still got Grep and Glob), so the builder omits it for the reviewer, chief-answer and miner, and ends their prompt with a note that the pass has no tools.
- **Any pass that keeps Read, Grep or Glob** must carry feat-51's confinement: a scratch copy as cwd, `blockReadsOutsideWorkingDirectories`, `disableAllHooks`, and denies for the home directory and system paths.
- **Engineer runs** keep the owner's user settings until the runner is on (5d), because those settings carry the guard hooks and push-main denies while the engineer still holds credentials. In group 4c, the guard hooks (`autonomy-gate`, `gate-self-merge`, `block-secrets`) and the push deny rules are copied into the script-written `--settings`, so they no longer depend on user settings. The deny rules are read from `claude/settings.example.json` at settings-write time, not duplicated, and a test fails if the push denies there and in the written settings differ. Inside the runner (on from 5d), engineer runs use `--setting-sources ""`.
- A role's skills come only from its declared `skills` list, mounted read-only.
- **Registry test.** `tests/escape_registry_test.sh` lists every `claude -p` in `bin/`. It accepts a call site only if it:
  - goes through `team_run_isolated` (the word right before `claude`); or
  - passes `--tools ""` literally (no-tool); or
  - is a registered confined pass carrying the feat-51 set.

  A pass with `Read` is never counted as no-tool. The test reads the call's arguments as an allowlist, not a ban list: it splits the text before the first ` -- ` into words, strips quotes from each word, and accepts only known words. Bare flags are `-p`, `--strict-mcp-config`, `--disable-slash-commands` and `--no-session-persistence`. Value flags take exactly one value each and may not repeat: `--agent` (a literal card name), `--permission-mode dontAsk`, `--tools ""`, `--setting-sources ""`, `--settings`, `--agents`, `--max-turns <number>`, `--output-format json|text` and `--json-schema`. Anything else fails: a `--flag=value` form, an unquoted `$VAR`, `"${arr[@]}"` or `$(...)` in a flag position, a value that starts with `-`, a shell operator glued to a word, or a variable set in front of `claude` other than `DNW_*`. `--permission-mode`, `--setting-sources`, `--strict-mcp-config`, `--settings`, `--agents`, `--agent` and `--tools` are required.

  A no-tool pass takes `--settings <dir>/pass-settings.json` and `--agents <dir>/pass-agents.json` from one `team_pass_files <agent> <dir> notools` call, and no other source. The call must be a command (not a comment, string or heredoc line), name the same agent as `--agent`, come before the `claude` call in the same function, be the last such call for that directory, and not be followed by another line that names the pass files. Every variable in `<dir>` may only ever be assigned `""` or a fresh `mktemp -d` (whose template sits under `${TMPDIR:-/tmp}` or under another such variable) anywhere in the file, and may not be changed by `read`, `for`, `printf -v`, `unset` or `eval`; the file may not redefine `team_pass_files`. A confined Read pass is `--tools "Read,Grep,Glob"` in a registered file only. Its `--settings` path is named on exactly one line outside the call, a `jq -n '{disableAllHooks: true, ...}'` redirect that carries `blockReadsOutsideWorkingDirectories: true` and the `Read(~/**)` deny, and that line runs before the call. Its `--agents` path is named on exactly one line, a `team_pass_agents <same agent> <path>` command before the call. The rules are lexical: they do not follow control flow, so an `if false` around the call still counts. `tests/escape_host_pass_test.sh` runs the real passes against canary files for that. Until the runner and group 6 land, three call sites are listed exceptions, each removed by its group and failing the test when it goes stale: the engineer pass in `team-dispatch` (5d), the librarian (6) and the mechanic (7). Until group 6 the librarian's script-written settings confine its reads to its working directory and deny edits under `~/.claude` and the guard hooks, which is what the owner's user settings gave it before `--setting-sources ""`.

### D7. The librarian works on a copy

The librarian model runs on a scratch copy of `lessons/` with no `.git`, as its cwd. The D6 set confines only Read, so its script-written settings also allow `Write(./**)` and `Edit(./**)` only and deny `Write` and `Edit` for the home directory, `$TEAM_CONFIG_DIR`, `$TEAM_STATE_DIR` and system paths. It runs with `dontAsk` and `--tools "Read,Grep,Glob,Write,Edit"`. The script copies back only validated `lessons/*.md` regular files, through `team_out_copy` rules, and commits with `team_git_trusted`. The config repo's allowed `remote.origin.url` is its configured GitHub repo in either form, `https://github.com/<config repo>.git` or `git@github.com:<config repo>.git`, so an owner's ssh clone is accepted. The push always names the HTTPS URL on the command line with the command-line `gh` credential helper.

### D8. Escape suite

`tests/escape_*_test.sh` run the real host code paths against a fake `claude` that plants one escape per case. The host paths are: tick, seed, hand-back, copy-out, push checks, resume, gc, migration, librarian and chief-answer input. Each case asserts that a canary never ran and that nothing planted was trusted. The cases are listed in [`research.md`](research.md#escape-cases).
- Cases needing a working `bwrap` (credential reads, mounts, network, TIOCSTI, limits) run on `ubuntu-latest` when bwrap works there. Otherwise they print `skip (no bwrap)`, never `ok`.
- The macOS job runs only the host-side cases.

### D9. Threat model rule

`openspec/config.yaml` gains a proposal rule: a change that alters what a model run can write, or what a team script reads back from a run, includes a `## Threat model` section with both columns. The reviewer and the chief see it at plan time. A mechanical finding in feat-55's `team_plan_check` is an optional follow-up, once feat-55 lands.

### D10. Seeded lessons

`examples/team/lessons/trust-boundary-*.md` holds one lesson per class. The classes are: git config and hooks; worktree shared config; refs and replace; user settings in model passes; local markdown parsers; here-strings and temp files; credentials in a run; files read by name from a run directory; CI paths in a pushed branch. Each lesson names its enforcing test and carries `last_verified`.

## Migration from today's scripts (reordered)

Each group is test-first and about 500 changed lines or fewer. Landing order: 1, 2, 3, 4a, 4b, 4c, 4d, 5a, 5b, 6, 5c, 5d, 5e, 7, 8.
1. **Primitives:** `team_read_trusted`, `team_git_trusted` (D5), `team_git_seed`, `team_out_copy`, and the `team_identity` key. The chief-answer `CLAUDE.md` read switches to D4.
2. **Host-pass settings and reviewer confinement:** D6 for reviewer, chief-answer, librarian and miner (not engineers). The reviewer moves to stdin with `--tools ""`. Adds the registry test.
3. **Own clone and cache re-seed:** D2, including quarantine, re-clone and superseded runs.
4. **Hand-back with host checks**, in four PRs:
   - 4a: `/in`, `/out` copy-out, the `result.json` schema, `HANDOFF.md`, the `TEAM_IN`/`TEAM_OUT` paths and the `handback_max_mb` key. Until 4c the schema also accepts the legacy `pr` URL that engineers still write, checked by today's `pr_url_ok`. 4c removes it, in the same PR that stops engineers pushing.
   - 4b: bundle verify and the host checks (CI paths, gitleaks, commit-msg, identity).
   - 4c: dial, push, PR, and the secret check on posted text. The guard hooks and deny rules move into the engineer's script-written settings. `eng.md` and the role cards stop pushing, and `DEFAULT_TOOLS` drops the `gh` entries.
   - 4d: screenshot proof upload to `team-proof/<key>`.
5. **bwrap runner**, in five PRs. `runner` defaults to `off` until 5d:
   - 5a: runner core, mounts, binds, engineer `--setting-sources ""`, config keys; non-`eng` roles blocked while the runner is on.
   - 5b: the cgroup scope and limits, live escape cases, `dnw-doctor` and installers.
   - 5c: the `runner/` Node proxy and forwarder programs and their `node:test` suites, with the runner still off and nothing wired. The plan-token spike runs against these real programs.
   - 5d: the wiring. `team-run-isolated` starts and stops the per-run sockets. `runner` defaults to `auto`, `off` is deprecated, and the cache quarantine and re-seed run again. This group also adds the mode DMs and the config keys.
   - 5e: the host prefetch of CI results and review comments into `/in` on resume.

   **From 5d on, in forwarder mode, `eng` runs hold no real credential, the librarian is confined (group 6 landed first), and other roles are blocked until group 7. This is the first point where the boundary exists.**
6. **Librarian on a copy:** D7. It lands before 5c and 5d.
7. **Roles and mechanic** on the runner, with skills mounting and the `mcp_servers` command check. This lifts the role block. PR #104's `sandboxed()` is removed.
8. **Threat-model rule and lessons:** D9, D10, and the #108 temp-file escape case.
9. **Later, separate change:** a Podman backend on the dev VM. Optionally, the feat-55 plan-check finding.

Open PRs:
- **#88 (feat-48 permissions).** Keep `.claude/team.json`, its validator and `env -i`. Read the file through `team_read_trusted` at the resolved sha. Drop the refs fallback and the git-config baseline under `$TEAM_STATE_DIR`. After group 3 nothing a run writes reaches a host git config. Its `env` validation becomes D1's credential-name refusal.
- **#92 (feat-48 sandbox).** The Claude Code sandbox settings protect engineers until the runner is on (5d). Inside the runner they are switched off (no nested sandbox).
  - Drop `allow_unsandboxed_checks`.
  - Drop the macOS `sandbox-exec` profile, since seatbelt is rejected.
  - The shared-`.git` write rules go with group 3.
  - The gate sandbox must stop binding the host `/tmp` (T19).
  - It does not hide `~/.config/gh`, so it does not close T15. Only group 5d does.
- **#104 (feat-52 mechanic).** `sandboxed()` is replaced by `team_run_isolated` in group 7, with a bundle hand-back. **Merge condition for #104:** it merges only with the refusal built in, so `team-mechanic` exits 3 with `mechanic is not on the runner yet` whenever `runner` is not `off`, or it waits until group 7. Until then, its host git and `scripts/` calls must not run in a directory its sandboxed tests wrote: run tests on a copy, or hold the merge.

## Mapping to the always-on dev VM

- The dispatcher, state directory, cache, proxy and forwarder run on the VM under the owner's user, with systemd user timers.
- The bwrap runner works there unchanged.
- Group 9 adds `runner: podman` (rootless, default seccomp, cgroup limits). That is the plan's "container per run" level.
- A microVM backend stays the optional third level.
- The host trusts only GitHub by sha and `/out`. A verifier container (feat-53) uses the same runner, with a preview-bypass token as its only declared crossing.

## Risks / Trade-offs

- **Token mode accepts that the plan token can be exfiltrated.** In token mode the run holds the real plan token, `api.anthropic.com` is reachable directly, and none of the forwarder's checks (models, request cap, server tools) apply. A hostile run can leak the token through CDN fronting on registry hosts, or by encoding it in text the host posts. The posted-text and patch checks catch only literal copies. They are defence in depth, not a closure. While token mode is active the dispatcher DMs the owner on every mode change and daily, with a link to the revoke-and-reissue steps (`claude setup-token`). Leaving token mode, or any suspicion, means revoke and reissue.
- **No seccomp under bwrap.** A kernel exploit, or syscalls such as `ptrace` or `keyctl` within the namespace, are not filtered. Accepted for the laptop. Podman on the dev VM closes it.
- **Existing `on: push` workflows still run the run's code** (its tests) with whatever secrets those workflows expose. This is the same as a collaborator's branch. CI-path changes are held, but the owner should keep self-hosted runner secrets out of `on: push` jobs.
- **Package registries are exfiltration channels** for repo content: a run could publish a package with a stolen key it does not have, or encode data in requests. Private repos are limited to registries, and the run holds no credentials to publish with.
- **Registry CDNs allow fronting.** The allowlisted registries sit on shared CDNs, and CONNECT-level filtering by name cannot stop SNI or Host fronting to other tenants on the same edge IPs. That is an exfiltration channel for repo content. It is accepted because a run holds no credential worth sending, and private repos are limited to registries only.
- **Engineers lose the GitHub feedback loop.** The host prefetches CI results and review comments into `/in` on resume (feat-53 fix rounds).
- **Re-seeding clones costs time** on first run per repo after group 3, and per-run clones cost disk. `--no-local` clones from a local cache are fast. Measure in group 3.

## Owner decisions (19 Dec 2026)

All decisions are settled:
1. **Runner:** bubblewrap only now. Podman comes later on the always-on dev VM, in a separate change.
2. **Egress:** runs get no `github.com` egress (nor `api.github.com`, gists or `*.githubusercontent.com`). The host prefetches what they need into `/in`. Private repos get package registries only.
3. **Claude credential:** the owner has a subscription plan, not API credit. The run holds a dummy token, and the host forwarder swaps in the owner's plan OAuth token (`CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token`). Group 5c starts with a spike proving Claude Code works through the forwarder with a plan login. If it fails, the fallback is the plan token inside the run with the locked-down egress, and the dispatcher DMs the owner which mode is active, on every change and daily. Token mode knowingly accepts that the token can be exfiltrated (CDN fronting, encoding in posted text) and that no forwarder limits apply. The posted-text check is defence in depth only. **Revoke and reissue** (D1): revoke in the Claude account settings, run `claude setup-token` on the host, update `CLAUDE_CODE_OAUTH_TOKEN` in the timers' environment, then run `team-dispatch --dry-run`.
4. **CI-path changes** from runs (`.github/`, CI config, `CODEOWNERS`, `.claude/` and the other D3 paths) go to `needs-human`. There is no fork push.
5. **Node for the runner's two host programs:** Node 22.12+ (standard library only) is allowed for the allowlisting proxy and the token-swapping forwarder. The stack rule becomes "Node: drive/ and the runner's proxy and forwarder only".
6. **Process:** every group goes plan, then an independent plan check by a reviewer subagent, then implementation (tasks.md, How to work this change).

## Open questions

None for the owner. Implementation uncertainties are in [`research.md`](research.md#uncertainties).
