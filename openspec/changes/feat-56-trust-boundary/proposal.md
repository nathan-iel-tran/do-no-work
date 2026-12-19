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
- **No credentials in a model run.** Every engineer-class run (`eng`, `designer`, roles, `mechanic`) runs through one runner, `team_run_isolated`, in a rootless container (Podman), or under bubblewrap when Podman is not installed, with no `gh` login, no ssh keys, no owner `HOME`, no `pass`, no Docker socket and network limited to an allowlist. On macOS it runs under `sandbox-exec` with the same rules.
- **Only an artifact crosses back.** A run hands back a git bundle of its branch and a `result.json` in its run directory. It never pushes and never calls `gh` for writes. The host checks the result against a strict schema, verifies the bundle into a fresh scratch repository with a hardened git environment, and pushes the branch and opens the PR itself with the PR body from the run directory, read as data.
- **Trusted reads go to GitHub by sha.** Repo policy the host acts on (`.claude/team.json`, the default-branch head, file contents for checks) is read with `gh api` at a commit sha the host resolved itself, never from a clone, a ref, `$TEAM_STATE_DIR` or any path a run could write.
- **The shared clone cache stops being shared with runs.** Each run gets its own clone, made from the host-only cache with `git clone --no-local --no-hardlinks`, so nothing a run writes reaches the cache, a later run or a host git command. The host never runs git in a directory a run could write, and `--gc` deletes run directories without running `git status` in them.
- **One hardened git for the host.** Every host git call on a repository that ever held run data goes through `team_git_trusted`, which sets `GIT_CONFIG_NOSYSTEM`, an empty global config, `core.hooksPath=/dev/null`, `core.fsmonitor=false`, `GIT_NO_REPLACE_OBJECTS` and `protocol.allow` rules, and refuses a repository whose `.git` is a file or a symlink.
- **Model passes with no settings sources.** Every headless `claude -p` the scripts start runs with `--setting-sources ""` and only the `--settings` file the script writes, as feat-51 does, so the owner's user settings never widen a bot.
- **An escape suite in CI.** `tests/escape_*_test.sh` plants each known escape (hooks, fsmonitor, hooksPath, sshCommand, gitfile, symlinked `.git`, replace refs, alternates, moved refs, repointed remote, writes outside the run directory, reads of host credential paths, a full temp directory) inside a run and asserts the host neither executes it nor trusts it. Every script that starts a run is listed in it, and a new one fails CI until it is.
- **Threat model in boundary specs.** A spec or plan that changes what a model run can write or what the host reads back carries a `## Threat model` section: what the agent can write, and what the host trusts afterwards. The feat-55 plan check fails a plan whose issues touch a boundary path without it.
- **Lessons.** The librarian gets one seeded lesson per escape class, each pointing at the check that now enforces it.

## Non-goals
- No change to the guard hooks (`autonomy-gate`, `autonomy-toggle`, `gate-self-merge`, `openspec-autonomy`) or to the deny rules in `claude/settings.example.json`. Issue #108 (here-strings in those hooks) is fixed by its own PR; this change only adds its class to the escape suite.
- No microVM per run (Firecracker, gVisor, Vercel Sandbox) now. The runner is pluggable so one can be added if a host or employer asks for it.
- No rootful Docker, no `sudo` from any script, no edit to any Claude Code settings file. Installing Podman and `uidmap` is a one-time step the owner runs, documented, never scripted.
- No change to the chief's interactive session, the label-actor check, fenced untrusted text or the merge rules.
- No implementation code in this change: it is the spec.

## Impact
- Specs: new capability `trust-boundary`; `software-team` gains ADDED requirements for the plan-time threat-model check and seeded lessons.
- Guard hooks and deny rules: not touched. Guard files on the `dnw-apply` alert list that change when this is built: `bin/team-dispatch`, `bin/team-lib.sh`, `claude/agents/eng.md`; `bin/team-run-isolated` (new) is added to the list.
- What an unattended agent can do afterwards that it could not before: nothing. It loses the owner's `gh` login, ssh keys, `HOME`, the shared clone and open network. It can no longer push or open a PR; the host does both from the artifact it hands back.
- Open PRs: #88 reads policy through `team_read_trusted` (GitHub API by sha) instead of refs or a state-dir baseline, and drops its git-config baseline. #92 (Claude Code's Bash sandbox for the engineer) becomes defence in depth inside the runner rather than the boundary; its `.git` write-denies stop being needed once the run has its own clone. #104's `sandboxed()` is replaced by `team_run_isolated`, and the mechanic hands back a bundle like any engineer.
- Already-installed machines: after `dnw-apply`, `team-dispatch` refuses to start an engineer run until a runner is available (Podman, or bubblewrap with `slirp4netns`). `dnw-doctor` names what is missing and the owner installs it once. The owner's `claude setup-token` stays where it is; the runner passes only the Claude token into the run.
- Always-on dev VM (the owner's planned next host): the same runner with `runner: podman` is that plan's "container per run" level. Nothing in it is specific to the laptop.
