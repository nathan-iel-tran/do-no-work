## How to work this change
- Test first in every group: add the failing escape or unit case, see it fail on the current code, then change the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no comments, small functions. Tests use a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with fake `gh` and `claude`; a canary is a file a planted command would create.
- Each group is one PR of about 500 changed lines or fewer, including tests and docs. The groups land in order. Each leaves the team working.
- Every group: changelog fragment (`scripts/changelog.sh next feat`); `docs/team.md` Security model kept current; `docs/scripts.md`, `docs/config.md`, `docs/REFERENCE.md` when a script or key changes; both installers when a file is added; `./tests/run-all.sh`, `./scripts/public-safety-check.sh`, `openspec validate --all --strict`.

## 1. Primitives and trusted reads
- [ ] 1.1 Tests: `team_read_trusted` resolves the default-branch sha and decodes contents through fake `gh`; an API error fails with no local fallback; a missing file is reported distinctly
- [ ] 1.2 Tests: `team_git_trusted` sets the env and `-c` flags (assert through a fake `git` on PATH), refuses a gitfile `.git`, a symlinked `.git` and a target under the run root; a real-git case where a hidden bare repo with `core.fsmonitor` is not used (escape case 12)
- [ ] 1.3 Escape test: the chief-answer input with a moved `origin/HEAD` and a `refs/replace` object in the cache still carries GitHub's `CLAUDE.md` (escape cases 6, 7)
- [ ] 1.4 Implement both helpers in `bin/team-lib.sh`, switch the chief-answer `CLAUDE.md` read and `prepare_clone`'s git calls to them

## 2. Model passes load no settings sources
- [ ] 2.1 Tests: argv of the reviewer, chief-answer, librarian and miner passes holds `--setting-sources ""`, a script-written `--settings` file and `--agents`
- [ ] 2.2 Test: `tests/escape_registry_test.sh` lists every `claude -p` in `bin/` and fails on one that is neither a runner call nor a registered no-tool pass (escape case 20). Seed it with a deliberately unregistered fixture script to see it fail
- [ ] 2.3 Escape test: a run writes `.claude/settings.local.json` with a hook and a `.mcp.json`; the resume and the reviewer pass load neither and no canary runs; the reviewer's cwd is a scratch directory holding the PR diff from GitHub (escape case 18)
- [ ] 2.4 Implement the flags and the `--agents` builder shared with `team-security`

## 3. Own clone per run (closes the shared-cache hole)
- [ ] 3.1 Escape tests with real git: a fake engineer sets `core.fsmonitor`, `core.hooksPath`, `core.sshCommand`, `diff.external`, a `filter` with `.gitattributes`, and `post-checkout`/`reference-transaction` hooks in `/work`; the next tick claims a second issue in the same repo; no canary is created (escape cases 1 to 4)
- [ ] 3.2 Escape tests: `/work/.git` replaced by a gitfile pointing at the cache, and by a symlink; cache config and refs unchanged afterwards; `objects/info/alternates` naming a host path is not followed by the host (escape cases 5, 8)
- [ ] 3.3 Escape test: `--gc` on a merged PR's run directory with `core.fsmonitor` set deletes it with no canary; the stale-run path in `prepare_worktree` does the same
- [ ] 3.4 Implement: run directories under `$TEAM_STATE_DIR/runs/<key>/work` made with `team_git_trusted clone --no-local --no-hardlinks` at the trusted base sha; drop `git worktree add` and `safe-worktree-remove` for runs; resume reuses `/work`; migration of existing worktrees (finish them, then gc)

## 4. Artifact hand-back (the host pushes)
- [ ] 4.1 Tests: `result.json` closed schema per status; the extra key `pr`, oversized strings and the fence token are each `invalid result file: <reason>` (escape case 11)
- [ ] 4.2 Escape tests with real git: a bundle with an extra ref, with a tag, with history not containing the base, over `handback_max_mb`, with a corrupt object, and with a `.gitmodules` change; each is `bundle refused: <reason>` and fake `gh`/`git push` record no call (escape case 10)
- [ ] 4.3 Tests: a valid hand-back pushes `team/<key>` without force and runs `gh pr create --head team/<key> --body-file <host copy>`; the PR URL is recorded; a body without `## Lessons` is refused before any push; the autonomy dial set to stop pushes blocks the run and keeps the bundle
- [ ] 4.4 Implement `team_handback_accept`; host writes approved comments and later check results into `/io`; update `claude/agents/eng.md` and role cards (no push, no `gh` writes, write the bundle); `DEFAULT_TOOLS` drops the `gh` entries

## 5. Runner, bubblewrap backend
- [ ] 5.1 Tests: `auto` picks Podman, then bwrap with socat, then `sandbox-exec`; with none, `blocked` with `no isolated runner: <missing>` before any clone; rootful Docker alone gives `blocked`; no unsandboxed path remains
- [ ] 5.2 Tests: argv of the bwrap backend (`--unshare-all --die-with-parent --new-session`, read-only system binds, tmpfs `HOME` and `/tmp`, the three mounts, the proxy socket); the env is exactly the allowlist
- [ ] 5.3 Live escape tests (run when `bwrap` works, else `skip (no bwrap)`): reads of owner credential paths fail, writes to the cache, state dir and settings fail, TCP to a non-allowlisted host and to loopback fails, TIOCSTI fails, and no `gh` token is readable, so a run cannot label another issue (escape cases 13 to 16, 19)
- [ ] 5.4 Implement `bin/team-run-isolated` (bwrap backend), the allowlisting proxy start and health check (`runner proxy unavailable`), `runner` and `handback_max_mb` config keys; `dnw-doctor` reports missing `bwrap` or `socat`; both installers

## 6. Runner, Podman and macOS backends
- [ ] 6.1 Tests: Podman argv (`--userns=keep-id --cap-drop=ALL --security-opt=no-new-privileges --read-only --network=none`, limits, mounts, proxy socket); `team-run-isolated build` builds a pinned image rootless and records its digest; the run record holds the digest
- [ ] 6.2 Live escape tests for Podman, same cases as 5.3, skipped without rootless Podman; macOS `sandbox-exec` profile cases on the macOS CI job
- [ ] 6.3 Implement both backends, reusing PR #92's profile generator for `seatbelt`; `dnw-doctor` names `podman` and `uidmap` and prints the one-time install line for the owner to run

## 7. Roles and the mechanic on the runner
- [ ] 7.1 Tests: a role's `skills` list is mounted read-only and no other skill is visible; `designer` runs through the runner with its MCP config
- [ ] 7.2 Tests: the mechanic's model-written tests run inside the runner on its own clone and the mechanic hands back a bundle; escape cases 1 to 5 against the mechanic path
- [ ] 7.3 Implement; remove `sandboxed()` from `bin/team-mechanic`

## 8. Librarian on a copy
- [ ] 8.1 Tests: the librarian model runs in a scratch copy of `lessons/` with no `.git`; a planted `.git/config`, a symlink and a file outside `lessons/` are not copied back; the commit holds only validated lesson files
- [ ] 8.2 Implement in `bin/team-librarian`

## 9. Threat model, lessons and the hook temp-file case
- [ ] 9.1 Tests (after feat-55 lands): `team_plan_check` raises `threat model missing for boundary files` for a boundary issue without one, and not for a docs-only issue
- [ ] 9.2 Test: each guard hook run with no writable temp directory and input over 64 KiB denies (escape case 17; passes once #108's fix is in)
- [ ] 9.3 Implement the plan-check finding; add the proposal rule to `openspec/config.yaml`; add the seven seeded lessons under `examples/team/lessons/`, each naming its test; `docs/team.md` Security model rewritten around the boundary statement and the threat-model table; diagram redraw
