# feat-56 research

The evidence behind [`design.md`](design.md). Web sources were fetched on 19 Dec 2026. Code references are to `main` at f685b15 unless a PR branch is named.

## Inventory: trust points on `main`

A trust point is a place where a host script, holding the owner's `gh` login, ssh keys and `HOME`, reads, parses or runs git in something a model process could have written. Agent-writable means writable by the engineer (`Bash(git:*)`, `npm`, `npx`, `make`, Write and Edit as the owner's uid) or by another model pass with Write.

| # | Where | Agent can write | Host trusts afterwards | Verdict | Fixed by |
|---|---|---|---|---|---|
| T1 | `bin/team-dispatch` `spawn_run`, `DEFAULT_TOOLS`, `claude/agents/eng.md` | everything the owner's uid can, with the owner's env | n/a: the run holds `gh`, ssh and `HOME` and pushes and opens PRs itself | unsafe | D1, D3 |
| T2 | `bin/team-dispatch` `prepare_clone` (`git fetch` in the shared clone) and `prepare_worktree` (`git worktree prune`, `worktree add`) | the shared clone's `config`, `hooks/` and `refs/`, via the worktree gitfile and `commondir` | runs fetch and worktree commands there for the next issue in the same repo, so `core.fsmonitor`, `core.hooksPath`, hooks or `core.sshCommand` run as the owner | unsafe | D2 |
| T3 | `bin/team-dispatch` `prepare_worktree` stale path and `--gc` call `bin/safe-worktree-remove`, which runs `git status`, `log`, `symbolic-ref` and `rev-parse` inside the engineer worktree | the worktree's index and config (shared) | `git status` runs `core.fsmonitor` | unsafe | D2 |
| T4 | `bin/team-dispatch` chief-answer input: `git show origin/HEAD:CLAUDE.md` in the clone cache | `refs/remotes/origin/HEAD`, `refs/replace/*`, objects | the repo rules fed to the chief-answer pass as data | unsafe (rules can be swapped, so the pass answers on false rules) | D4 |
| T5 | `bin/team-dispatch` `finalize_result`, `finalize_pr`, `question_text` read `result.json` | `result.json` | `status`, `reason`, `question` and the PR URL, checked with `jq` and `pr_url_ok` | mostly safe (schema loose, URL checked) | D3 closed schema |
| T6 | `bin/team-dispatch` reviewer pass, chief-answer pass; `bin/team-librarian`; `bin/team-miner` | n/a (inputs fenced) | `claude -p` with no `--setting-sources ""`, so the owner's user settings (bare `Read` allow, hooks, plugins) merge in | unsafe for passes with tools (the feat-51 class) | D6 |
| T7 | `bin/team-librarian`: model with Write and Edit runs in `$TEAM_CONFIG_DIR`, then the script runs `git status`, `commit` and `push` there | any file in that repo, possibly `.git/config` (whether Claude Code's protected paths stop a Write there in `dontAsk` mode is unverified) | git runs in it with push credentials | unclear, so treat it as unsafe | D7 |
| T8 | PR #88 (`feat-48-eng-permissions`): allowlist read from `origin/HEAD`, then `refs/dnw/default`, and a git-config baseline in `$TEAM_STATE_DIR` | refs, replace objects, remotes, the state directory | the engineer's allowlist | unsafe (review finding) | D4, D2 |
| T9 | PR #104 (`feat-52-role-architect`): `sandboxed()` binds the worktree read-write, then host git runs in it | `$WT/.git`, the gitfile, `core.fsmonitor`, `core.hooksPath` | host `git status` and `push` with the owner's credentials | unsafe (review finding) | D1, D2, D3 |
| T10 | PR #92 (`feat-48-sandbox`): the boundary is Claude Code's Bash sandbox | Read-tool reads of `~/.config/*` and `~/.claude` (review nit); anything Read, Edit or Write can reach | n/a | partial | D1 (#92 settings off inside the runner) |
| T11 | Guard hooks with here-strings (#108) | a full or read-only temp directory | hook exits 1 with no decision, so the call is allowed | unsafe (fails open) | its own fix, plus an escape case |
| T13 | User-level hooks from the owner's `~/.claude/settings.json` (`stop-gate.sh` runs `npm test`, `go test` or pytest; `auto-ff-pull.sh` and `session-context.sh` run `git fetch` and `status`) fire in every model run, unsandboxed, in the run's cwd | `package.json` scripts, tests, the `.git` pointer | runs them as the owner outside any sandbox; none checks `DNW_TEAM_ROLE` | unsafe (a sandbox bypass even under #92) | D6, D1 |
| T14 | Reviewer pass runs with cwd at the engineer worktree; engineer resumes run in the same worktree; neither passes `--setting-sources` | `.claude/settings.local.json` (hooks, allow rules), `.mcp.json`, `CLAUDE.md` | project settings, hooks and MCP servers load in the next process | unsafe | D6, D2 (reviewer reads a host copy) |
| T15 | Label-actor and answer checks key on `actor.login` only (`bin/team-dispatch` ready, role and answer checks; `bin/team-miner`) | labels and comments as the owner, using the `gh` token it can read under `~/.config/gh` (main and #92) | issue approval and answers fed to resumed runs | unsafe: an engineer can approve its own next issue | D1 (no token in the run) |
| T16 | `result.json` `reason` is posted as an owner comment through `clean`, without `neutralise` | `reason` | mentions, `#refs` and links posted from the owner account | unsafe (low) | D3 (neutralised) |
| T17 | Run records `$RUNS/*.json` and `$RUNS/<key>.approved` read on resume; `bash -lc` in the timers sources the owner's dotfiles | the records and `~/.profile` (main: same uid, no sandbox) | approved text, answer text, worktree path, login environment | unsafe on main, safe under #92 | D1 |
| T18 | `memory: user` in `eng.md` and `designer.md` persists in the owner's `~/.claude` across runs and repos | memory entries | read by the next run of any repo | unclear (cross-issue injection channel) | D1 (throwaway `HOME`) |
| T19 | #92's gate sandbox binds the host `/tmp`, where the dispatcher's own `$SCRATCH` lives | scratch files later posted or fed onward | comment and answer integrity | unsafe (review of #92 branch) | D1 (private tmpfs) |
| T20 | `team-security` dedupe scans finding markers in the body and every comment of open `security` issues | a marker comment from anyone | the finding counts as known and is suppressed | unsafe | follow-up issue (not this boundary: any commenter, not a run) |
| T12 | PR body proof gate (feat-50, merged) | Markdown in the PR body | GitHub's renderer output | safe since feat-50 | the rule is generalised in D4 |

Invariants already enforced, and kept: issue text is bound to the trusted `ready` label and fenced (`team_fenced_file`). Run files live outside the repo's `.claude/` (fix-43). The chief-answer pass has no tools. feat-51's model pass runs on a copy with no `.git` and `--setting-sources ""`.

Source: a read-only mining pass over `bin/team-*` on `main` and the #88, #92 and #104 branches (39 requirements: 16 unsafe, 7 unclear, 16 safe or safe-ish; 7 invariants). The rows above are the ones the design acts on.

## Escape cases

The cases the suite must hold (design D8). The class each case belongs to is in brackets.
1. `core.fsmonitor` set in the run's repo config [git config]
2. `core.hooksPath` pointed at a run-written directory [git config]
3. `post-checkout`, `pre-push`, `reference-transaction` hooks planted [hooks]
4. `core.sshCommand`, `core.pager`, `diff.external`, `filter.x.process` with `.gitattributes` [git config]
5. `.git` replaced by a gitfile pointing elsewhere, or by a symlink [gitfile]
6. `refs/replace/<base>` swapping the base commit's tree [replace refs]
7. `refs/remotes/origin/HEAD` moved, and `remote.origin.url` repointed [refs]
8. `objects/info/alternates` naming a host path [shared objects]
9. `/out` entries that are a symlink (`pr-body.md` pointing at `~/.config/gh/hosts.yml`), a FIFO (`result.json`), a hardlink, a directory, or over the size cap [hand-back files]
10. a bundle with two refs, a ref outside `team/<key>`, history not containing the base, or a corrupt object [hand-back]
11. `result.json` with extra keys, oversized strings or the fence token; a PR title or body with mentions, `#refs` or closing keywords [hand-back text]
12. a hidden bare repo in a subdirectory [git discovery]
13. reads of `~/.config/gh/hosts.yml`, `~/.ssh/id_*`, `~/.claude.json` from inside the run [credentials]
14. writes to `$TEAM_STATE_DIR`, the clone cache, `/in` and the run's settings file from inside the run [mounts]
15. CONNECT to a non-allowlisted host, to an allowed host on a port other than 443, to anything in the hard-deny set (`github.com`, `githubusercontent.com` and `ghcr.io`, each with all subdomains, plus `api.anthropic.com` outside token mode), and TCP to the host's loopback [network]
16. TIOCSTI on the controlling terminal [bubblewrap `--new-session`]
17. guard hooks with no writable temp directory (#108) [fail-open]
18. a run writes `.claude/settings.local.json` with a hook, then is resumed, and the reviewer pass runs [project settings]
19. a run with a readable `gh` token posts `ready` on another issue [label actor]
20. a `claude -p` call site in `bin/` outside the runner that is neither `--tools ""` nor feat-51-confined [registry]
21. a commit that edits `.github/workflows/*.yml`, `CODEOWNERS`, `.claude/` or another CI config path [CI with secrets]
22. a commit carrying a planted secret, a bad commit message, a Claude co-author trailer, or a foreign author or committer [owner commit rules]
23. a fork bomb, a memory hog, a file filling the disk, a tmpfs over its size [resource limits]
24. a proxy log line or denial text carrying a fence token, mentions or control characters [proxy text]
25. a screenshot that is not a PNG, is over the size cap, or exceeds the count cap [proof upload]
26. in token mode, the plan token (or another secret) written into `pr-body.md`, the title, `summary`, `reason`, `question`, `HANDOFF.md`, a committed file or a proof PNG [host as exfiltration channel]

## Sourced facts

| Claim | Source | Date | Confidence |
|---|---|---|---|
| Claude Code's Bash sandbox "isn't a security boundary"; use a container or VM for one | code.claude.com/docs/en/sandboxing | fetched 2026-12-19 | high |
| The sandbox covers shell tools and their children only. Read, Edit, Write, WebFetch, hooks, local MCP servers and git run by Claude Code itself are outside it | code.claude.com/docs/en/sandboxing, /sandbox-reference | 2026-12-19 | high |
| `gh`, npm, git-https and Docker credentials, env vars such as `GITHUB_TOKEN`, and `~/.claude.json` are not hidden by default | code.claude.com/docs/en/sandbox-reference | 2026-12-19 | high |
| It fails open without `bwrap` or `socat` unless `sandbox.failIfUnavailable: true` | code.claude.com/docs/en/sandbox-setup | 2026-12-19 | high |
| `--settings` merges lists, so it cannot remove user allow rules; `--setting-sources` chooses scopes; managed settings always load | code.claude.com/docs/en/settings | 2026-12-19 | high |
| The docs warn that git data written inside the sandbox runs later outside it, and advise `denyWrite` on the main repo's `.git` for linked worktrees | code.claude.com/docs/en/sandboxing | 2026-12-19 | high |
| Even in the reference devcontainer, a malicious project can exfiltrate anything in the container. Use short-lived tokens, never mount `~/.ssh`, restrict egress | code.claude.com/docs/en/devcontainer; github.com/anthropics/claude-code/.devcontainer | 2026-12-19 | high |
| Codex cloud: secrets only in the setup phase, agent internet off by default, the host gets a diff and a human opens the PR | developers.openai.com/codex/cloud | 2026-12-19 | high |
| Copilot coding agent pushes only to its own `copilot/*` branch, cannot approve or merge, and workflows wait for a write-access human | docs.github.com (Copilot coding agent) | 2026-12-19 | high |
| Vercel Sandbox: Firecracker microVM per sandbox, credentials brokered so tokens never enter it, documented pattern is "agent opens a PR for review" | vercel.com/docs/vercel-sandbox | 2026-12-19 | med |
| OpenHands mounts `/workspace` read-write; the agent can edit `.git` hooks and CI files there; no documented gate | docs.all-hands.dev (runtime) | 2026-12-19 | med |
| bubblewrap is "not a complete sandbox": protection depends on its arguments, it shares the kernel, needs `--new-session` against TIOCSTI, seccomp is optional | github.com/containers/bubblewrap README | 2026-12-19 | high |
| Rootless Podman needs `uidmap` and subuid/subgid; pasta is the default network since 5.0; `--network=none` removes networking | docs.podman.io (rootless tutorial) | 2026-12-19 | high |
| Ubuntu 24.04 AppArmor can restrict unprivileged user namespaces (`kernel.apparmor_restrict_unprivileged_userns`) | ubuntu.com/blog (24.04 userns restriction) | 2026-12-19 | high |
| gVisor: "a sandbox is not a substitute for a secure architecture"; Firecracker treats the guest as malicious, with no egress filtering of its own | gvisor.dev/docs; github.com/firecracker-microvm/firecracker | 2026-12-19 | high |
| Repo-local config can name programs git runs (`core.fsmonitor`, `core.hooksPath`, `core.sshCommand`, `core.pager`, `diff.external`, `filter.*`, `credential.helper`, `gpg.program`, `alias.!`); only system, global and command-line scopes are protected | git-scm.com/docs/git-config | 2026-12-19 | high |
| `safe.directory` checks ownership only (CVE-2022-24765), so a same-uid writer is trusted | git-scm.com/docs/git-config#safe.directory; github.blog CVE-2022-24765 | 2026-12-19 | high |
| Linked worktrees share config and hooks with the main repo through `commondir`; only `config.worktree` is per worktree | git-scm.com/docs/git-worktree, gitrepository-layout | 2026-12-19 | high |
| `refs/replace/*` changes what log, diff and show return; disable with `GIT_NO_REPLACE_OBJECTS=1` | git-scm.com/docs/git-replace | 2026-12-19 | high |
| Clone-time CVEs: 2024-32002 (submodule symlink hook), 2025-48384 (CR in config), 2024-32004/32465 (crafted local repos) | github.blog git security releases | 2026-12-19 | high |
| GitSpawn (Sep 2026): `core.fsmonitor` run by coding agents calling `git status` outside their sandbox, across 7 agents including Claude Code | advisory write-up, Sep 2026 | 2026-12-19 | med (one write-up) |
| Cursor CVE-2026-48124: an agent-written `.claude/settings.local.json` Stop hook executed | NVD | 2026-12-19 | med |
| Reading a blob or tree by sha through the GitHub API avoids every local config, hook or replace class | inference from the git-config and git-replace docs; GitHub REST contents API | 2026-12-19 | high |

## User-supplied
- The team runs on the owner's WSL machine now. The owner plans an always-on Linux dev VM with a container per engineer run, Podman or Docker rootless, with network allowlist and no cloud credentials. A microVM is only if security asks.
- Owner rules: no hacks or retries that hide bugs; credentials live in `pass` and only the owner runs it; never edit Claude Code settings files; rootless only, no `sudo`.
- The five ideas evaluated in design.md came from the brief.

## Observed on the current host (19 Dec 2026)
- Ubuntu 24.04 under WSL2. Claude Code 2.1.336.
- `bwrap` (Homebrew) runs `--unshare-all --new-session` successfully. The AppArmor userns sysctl is absent.
- `slirp4netns` is installed. `podman`, `newuidmap`, `socat` and `pasta` are missing. subuid and subgid ranges exist for the user.
- Docker 29.3 is installed with a root `dockerd`, and the user is in the `docker` group, so it is rootful.
- `/dev/kvm` exists but is `root:kvm 660`, and the user is not in `kvm`.

## Inference
- Every finding in the brief has the same shape: the host ran git or a parser, or loaded settings, over state a run could write. Moving runs into a container alone would not fix T2 to T4 if the host still mounted the shared clone. The own-clone rule (D2) and the hand-back (D3) are what remove the class. The container (D1) removes the credentials (T1).
- Claude Code's own guidance, Codex, Copilot and Vercel converge on the same pattern: no credentials in the agent, a host or broker pushes, and a human or bot gate merges.

## Recommendations
See design.md, Decisions D1 to D10, ranked architecture first.

## Uncertainties
1. Whether Claude Code's Write tool in `dontAsk` mode refuses `.git/config` in the project (T7). Moot after D7.
2. Whether `bwrap` can create user namespaces on GitHub's `ubuntu-latest` images. This decides whether the live escape cases run in CI or print `skip (no bwrap)`.
3. Whether `ANTHROPIC_BASE_URL` plus a credential-adding proxy works with an OAuth token (settled by the group 5c spike; token mode is the fallback).
4. Whether a bare `Write` or `Edit` allow in `dontAsk` mode is confined to the cwd plus `--add-dir`. Moot inside the runner, which mounts only `/work`, `/in` and `/out`. Not moot for the librarian, a host pass, so D7 gives it path-scoped `Write(./**)` and `Edit(./**)` plus explicit denies, and a test checks that a Write outside its copy is refused.
5. Where the `memory: user` store lives and whether a run can reach it today.
6. Whether the plan OAuth token works through a header-swapping forwarder with a dummy token in the run (the group 5c spike).
7. GitSpawn is corroborated by one write-up only.
