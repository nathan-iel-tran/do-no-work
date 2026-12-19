## Why
feat-56. The team's bots read, parse and run things an untrusted model process could have written, and each fix closes one instance of that class rather than the class itself. About 12 independent review rounds on one day were spent on it:

- feat-48 (PR #88, open): the dispatcher read the engineer allowlist from git refs (`origin/HEAD`, then `refs/dnw/default`) and a git-config baseline under `$TEAM_STATE_DIR`. The engineer has `Bash(git:*)`, `npx` and `make`, so it can move refs, add `git replace` objects, repoint remotes or rewrite the baseline.
- feat-52 (PR #104, open): sandboxed tests could rewrite `$WT/.git` (the gitfile, `core.fsmonitor`, `core.hooksPath`), so the host's later `git status` or `git push` ran their code with the owner's GitHub token and ssh keys.
- feat-51 (PR #103, merged): the auditor's model pass loaded the owner's user settings, which allow bare `Read`, so it could read host files outside its copy.
- feat-50 (PR #101, merged): a hand-written markdown parser for the screenshot proof gate was bypassed three rounds running; the fix was to ask GitHub's renderer.
- fix-45 (PR #107) and issue #108: here-strings in guard hooks fail open when no temp file can be written.

Two more instances follow from the code on `main` today, and neither is behind a PR:

- The engineer itself holds the owner's `gh` login, `HOME` and ssh keys: it runs `git push` and `gh pr create` (`claude/agents/eng.md`, `DEFAULT_TOOLS` in `bin/team-dispatch`). It reads untrusted issue text and runs repo code (`npm`, `npx`, `make`), so a prompt injection or a malicious dependency acts with the owner's credentials.
- Because the run can read the owner's `gh` token, it can apply `ready` to another issue or post an answer as the owner. Both pass the label-actor check, which compares logins only. The owner's user hooks (`stop-gate.sh` runs the repo's tests) also fire unsandboxed inside every bot run.
- Every engineer worktree is a `git worktree` of one shared clone per repo under `$TEAM_STATE_DIR/repos`, so the worktree's `.git` points into the shared `.git` (config, hooks, refs, objects). An engineer that writes `core.fsmonitor`, `core.hooksPath` or a hook there runs code in the dispatcher's next `git fetch` or `git worktree add` on that repo, for a later issue, with the owner's credentials.

The rule this change adopts: the host trusts nothing an engineer process could write, and that is enforced by where things run and what crosses back, not by checking each file the host reads.

## What Changes
- **No credentials in a model run.** Every engineer-class run (`eng`, `designer` and other roles, `mechanic`) starts through one runner, `team_run_isolated`, under bubblewrap (rootless, no `sudo`). The run has no `gh` login, no ssh keys, no owner `HOME`, no state directory and no clone cache. It runs in a systemd user scope with task and memory limits, plus file-size and disk limits. Its network goes through a host proxy that allows CONNECT to port 443 of package registries only, and never to GitHub. Claude is reached through a host forwarder. It swaps the run's dummy token for the owner's plan OAuth token (`claude setup-token`), so the run holds no real credential. If a spike shows that cannot work, the fallback is the plan token inside the run with the same locked-down egress, and the owner is told by DM. Once the runner is on (from group 5d, by default) there is no unsandboxed fallback, and `sandbox-exec` is not used on macOS. A Podman backend is added later, when the always-on dev VM exists.
- **Inputs in, artifacts out.** Host inputs go into a fresh host-owned `/in`, mounted read-only. The run writes only to `/work` (its own clone) and `/out`. After the run's processes are gone, the host copies out `result.json`, `pr-body.md`, `branch.bundle` and PNG screenshots, without following links, as regular single-link files within size caps. It validates only the copies.
- **The host pushes, after the owner's checks.** The bundle (`refs/heads/team/<key> ^<base>`) is verified into a fresh host-owned scratch clone. The host refuses extra refs and unrelated history, runs gitleaks and the owner's commit-msg rules over the range, and requires the configured bot identity on every commit. It routes changes to CI and agent-config paths (`.github/`, `CODEOWNERS`, `.claude/` and the like) to `needs-human`, and applies the autonomy dial. Only then does it push over HTTPS with a command-line-scope credential helper and open the PR, with a neutralised title and body and its own `Fixes #n`.
- **Own clone per run, caches re-seeded once.** A run's `/work` is cloned from a host-only cache before it starts. The host never runs git in it afterwards, and `--gc` deletes it without git. Because existing caches and worktrees may already be tainted, the first run after the change moves them all to a quarantine without running git in them. It then re-clones from GitHub and re-runs in-flight issues fresh from their approved text.
- **Trusted reads go to GitHub by sha.** Repo policy and content the host acts on (`.claude/team.json`, the `CLAUDE.md` for the chief-answer pass, the base sha, prefetched files) is read with `gh api` at a sha the host resolved itself.
- **Host passes load no settings sources.** The reviewer, chief-answer, librarian and miner passes run with `--setting-sources ""`. The reviewer gets the diff on stdin with no tools. Any pass that keeps Read gets feat-51's confinement. Engineer runs switch only inside the runner; until then the guard hooks and push denies move into their script-written settings.
- **An escape suite in CI** (`tests/escape_*_test.sh`, 26 cases, each covered by a task) runs the real host paths against a fake model that plants each escape, plus a registry test for every `claude -p` call site.
- **Threat model rule.** `openspec/config.yaml` asks every boundary change for a `## Threat model` section: what the agent can write, and what the host trusts afterwards. A feat-55 plan-check finding is optional, later.
- **Lessons.** Nine seeded lessons, one per class, each naming its enforcing test.

Nothing here is a boundary until group 5d lands. Before that, the engineer is still the owner's uid, unsandboxed, with the owner's credentials, and `runner` defaults to `off`. From 5d, `eng` runs are isolated, the librarian is confined (it lands first), and other roles are blocked with a clear reason until they move onto the runner.

## Non-goals
- No change to the guard hooks (`autonomy-gate`, `autonomy-toggle`, `gate-self-merge`, `openspec-autonomy`) or to the deny rules in `claude/settings.example.json`. Copies of the hooks are referenced from the script-written settings, and the hook files themselves are unchanged. Issue #108 is fixed by its own PR; this change adds its class to the escape suite.
- No Podman, microVM, rootful Docker or macOS `sandbox-exec` in this change. No `sudo` from any script. No edit to any Claude Code settings file.
- No push to forks. CI-path changes go to the owner instead.
- No change to the chief's interactive session, the label-actor check, fenced untrusted text or the merge rules.
- No feat-55 plan-check finding (an optional follow-up). No implementation code: this change is the spec.

## Impact
- Stack: the host-side proxy and forwarder are Node 22.12+ standard-library scripts in a new `runner/` directory, built like `drive/`. The owner allowed this. Group 5c changes `openspec/config.yaml`'s rule to "Node: drive/ and the runner's proxy and forwarder only".
- Specs: a new capability `trust-boundary`, and ADDED requirements in `software-team` for the threat-model rule and seeded lessons.
- Guard hooks and deny rules: not touched. No guard hook file changes, and the deny rules in `claude/settings.example.json` are only read, not edited. Files on `dnw-apply`'s alert list (docs/team.md, Guard files) that change when this is built: `bin/team-dispatch`, `bin/team-lib.sh` and `claude/agents/eng.md`. `bin/team-run-isolated` and `runner/` (new) join that list.
- What an unattended agent can do afterwards that it could not before: nothing. It loses the owner's `gh` login, ssh keys, `HOME`, the shared clone, GitHub egress and open network. It can no longer push, open a PR or label. Its CI-path changes wait for the owner.
- Open PRs:
  - #88 reads `.claude/team.json` through `team_read_trusted`, and drops the refs fallback and the git-config baseline.
  - #92's Claude Code sandbox settings are not used inside the runner (no nested sandbox). Until the runner lands they protect engineers, minus `allow_unsandboxed_checks`, the macOS profile, the shared-`.git` rules and the host `/tmp` bind.
  - #104's `sandboxed()` is replaced by the runner, and the mechanic hands back a bundle.
- Already-installed machines need more than `dnw-apply`. On Linux, engineer runs are `blocked` with `no isolated runner` until `bwrap`, `socat`, Node 22.12+ and a systemd user manager with `pids` and `memory` delegation are present. `dnw-doctor` names what is missing; nothing needs `sudo`. **On macOS no engineer run can start** until a later Podman-machine change. `dnw-doctor` says so, and the macOS CI job runs only the host-side escape cases. Hosts scheduled by cron without systemd are blocked the same way. The plan token (`CLAUDE_CODE_OAUTH_TOKEN`) stays in the timers' environment as today. The forwarder uses it host-side. The first run after group 3 quarantines and re-clones caches.
- Always-on dev VM (the owner's planned next host): the same runner works there unchanged, and the later Podman backend is that plan's "container per run" level.
