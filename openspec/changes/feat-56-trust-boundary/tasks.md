## How to work this change
- **Test first** in every group: add the failing escape or unit case, watch it fail on the current code, then change the code.
- **Code style:** Bash 3.2 and BSD tools, `#!/bin/bash`, no comments, small functions.
- **Test setup:** a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR`, with fake `gh` and `claude`. A canary is a file that a planted command would create.
- **Size and order:** each numbered group (or lettered part) is one PR of about 500 changed lines or fewer, tests and docs included. Groups land in order. Groups 4, 5a and 5b land back to back. Nothing is a boundary until 5b.
- **Every group:**
  - a changelog fragment (`scripts/changelog.sh next feat`);
  - `docs/team.md` Security model kept current;
  - `docs/scripts.md`, `docs/config.md` and `docs/REFERENCE.md` when a script or key changes;
  - both installers when a file is added;
  - green runs of `./tests/run-all.sh`, `./scripts/public-safety-check.sh` and `openspec validate --all --strict`.

## 1. Primitives
- [ ] 1.1 Tests: `team_read_trusted` resolves the default-branch sha and decodes contents through fake `gh`. An API error fails with no local fallback. A missing file is reported distinctly.
- [ ] 1.2 Tests: `team_git_trusted` sets the env and `-c` flags (asserted through a fake `git`). It refuses a gitfile `.git`, a symlinked `.git` and a target under the run root (real git).
- [ ] 1.3 Tests: `team_git_seed` clones from a local cache into an empty dir with `protocol.file.allow` scoped to that command. It refuses a non-empty or mounted target. It sets `team_identity`.
- [ ] 1.4 Tests: `team_out_copy` refuses a symlink, a FIFO (without opening it, within a timeout), a socket, a directory, a hardlink and an oversized file. It copies a regular file within its cap (escape case 9).
- [ ] 1.5 Escape test: the chief-answer input with a moved `origin/HEAD` and a `refs/replace` object still carries GitHub's `CLAUDE.md` (escape cases 6, 7).
- [ ] 1.6 Implement the four helpers in `bin/team-lib.sh`. Switch the chief-answer `CLAUDE.md` read.

## 2. Host-pass settings and reviewer confinement
- [ ] 2.1 Tests: the argv of the chief-answer, librarian and miner passes holds `--setting-sources ""`, a script-written `--settings` and `--agents`. Engineer argv is unchanged in this group.
- [ ] 2.2 Tests: the reviewer gets the host-fetched diff fenced on stdin, with `--tools ""`, an empty scratch cwd and no `--add-dir`. A run-written `.claude/settings.local.json` and `.mcp.json` are not loaded by the reviewer (escape case 18, reviewer half).
- [ ] 2.3 Test: `tests/escape_registry_test.sh` fails on a fixture call site with `--allowedTools "Read Grep Glob"` and no confinement, and on one with no `--tools ""`. It passes on the real `bin/` (escape case 20).
- [ ] 2.4 Implement the flags and a shared `--agents` builder (reusing `team-security`'s). Move the reviewer to stdin.

## 3. Own clone and cache re-seed
- [ ] 3.1 Escape tests (real git): a fake engineer plants `core.fsmonitor`, `core.hooksPath`, `core.sshCommand`, `diff.external`, a `filter` with `.gitattributes`, and `post-checkout` and `reference-transaction` hooks in `/work`. The next tick seeds a second issue in the same repo. No canary runs (escape cases 1 to 4).
- [ ] 3.2 Escape tests: `/work/.git` replaced by a gitfile pointing at the cache, or by a symlink. `objects/info/alternates` naming a host path. The cache is unchanged and no canary runs (escape cases 5, 8).
- [ ] 3.3 Escape test: `--gc` on a merged PR's run dir with `core.fsmonitor` set deletes it, and no canary runs.
- [ ] 3.4 Tests: migration moves every cache and worktree to `quarantine/<date>/` with no git call (a fake `git` records calls and fails on a quarantined path). It re-clones caches from fake GitHub. A `handoff` run is `superseded` and re-run fresh from its approved text. `--gc` drops a 15-day-old quarantine with no git.
- [ ] 3.5 Implement run dirs `runs/<key>/{work,in,out}` with `team_git_seed`. Drop `git worktree add` and `safe-worktree-remove` for runs. Add the migration.

## 4. Hand-back with host checks
- [ ] 4.1 Tests: `/in` is created fresh and the run dir has no host-written file outside `/in`. The `result.json` closed schema holds per status: an extra key, an oversized string and the fence token are each `invalid result file: <reason>` (escape case 11).
- [ ] 4.2 Escape tests (real git): a bundle with an extra ref, a tag, `HEAD`, history without the base, an oversized bundle and a corrupt object are each `bundle refused: <reason>`. Fake `gh` and push record no call (escape case 10).
- [ ] 4.3 Tests: commits touching `.github/workflows/ci.yml`, `CODEOWNERS`, `.claude/settings.json` and `.gitlab-ci.yml` give `needs-human: change to <path>` with the bundle kept. `allow_ci_paths` lets them through (escape case 21).
- [ ] 4.4 Tests: a gitleaks finding (fake `gitleaks`), a bad commit message, a Claude co-author trailer and a foreign author or committer each refuse the push. The secret is never quoted (escape case 22).
- [ ] 4.5 Tests: a valid hand-back pushes `team/<key>` with no force, over the host-set HTTPS remote, with the credential helper given at command-line scope and `GIT_CONFIG_GLOBAL=/dev/null`. `gh pr create` gets the neutralised title and body plus `Fixes #<n>`. A dial set to stop pushes blocks and keeps the bundle.
- [ ] 4.6 Tests: screenshot proof. PNGs from `/out/proof/` go to `team-proof/<key>` and into the host-built Proof. A non-PNG, an oversized file and too many files are refused (escape case 25).
- [ ] 4.7 Tests: the engineer's script-written settings carry the guard hooks and push deny rules.
- [ ] 4.8 Implement `team_handback_accept` and the checks. Update `eng.md` and the role cards (no push, no `gh` writes, write the bundle with the exact command). `DEFAULT_TOOLS` drops the `gh` entries. Copy the guard hooks into the settings.

## 5a. bwrap runner
- [ ] 5a.1 Tests: `auto` needs `bwrap`, `socat`, `prlimit` and a passing probe. Otherwise `blocked` with `no isolated runner: <missing>` before seeding. Rootful Docker alone gives `blocked`. No unsandboxed path remains.
- [ ] 5a.2 Tests on bwrap argv: unshare and die flags, `--cap-drop ALL`, read-only system and `claude` binds, no path under `HOME`, size-capped tmpfs, `/in` and `/run-config` read-only, hook copies referenced by the settings, and the `prlimit` wrapper. The env is exactly the allowlist. Engineer argv holds `--setting-sources ""`.
- [ ] 5a.3 Live escape tests (`skip (no bwrap)` otherwise): credential paths are absent, writes to the cache, state dir, `/in` and `/run-config` fail, TIOCSTI fails, the fork bomb, memory, file-size and tmpfs limits hold, and an oversized run dir is refused before copy-out (escape cases 13, 14, 16, 19, 23).
- [ ] 5a.4 Implement `bin/team-run-isolated` and the keys `runner`, `runner_limits`, `runner_max_disk_mb`, `handback_max_mb` and `team_identity`. Add the credential-name refusal for role `env` and `mcp_servers`. `dnw-doctor` reports missing tools. Update both installers.

## 5b. Proxy policy and Claude forwarder
- [ ] 5b.1 Tests: the proxy allows CONNECT 443 to a configured registry only. It refuses other ports, `github.com`, `api.github.com`, `gist.github.com`, `*.githubusercontent.com` and `api.anthropic.com`. A private repo gets registries only (escape case 15).
- [ ] 5b.2 Tests: the forwarder accepts only the Messages paths and adds the key, and the run env holds no Claude credential. Either socket down gives `runner proxy unavailable`. The OAuth fallback, when configured, passes the token and allows `api.anthropic.com`.
- [ ] 5b.3 Tests: a denied host name with a fence token, mentions and control characters is cleaned, neutralised and fenced in a blocked comment (escape case 24).
- [ ] 5b.4 Implement the proxy and forwarder (host-side, rootless, fail closed) and the prefetch of CI results and review comments into `/in` on resume.

## 6. Librarian on a copy
- [ ] 6.1 Tests: the librarian runs confined in a scratch copy of `lessons/` with no `.git`. A planted `.git/config`, a symlink and a file outside `lessons/` are not copied back.
- [ ] 6.2 Implement in `bin/team-librarian`.

## 7. Roles and the mechanic on the runner
- [ ] 7.1 Tests: a role's `skills` are mounted read-only and no other skill is visible. `designer` runs through the runner with its MCP config.
- [ ] 7.2 Tests: the mechanic's model-written tests run in the runner on its own clone and it hands back a bundle. Escape cases 1 to 5 run against the mechanic path.
- [ ] 7.3 Implement. Remove `sandboxed()` from `bin/team-mechanic`.

## 8. Threat-model rule, lessons, hook temp files
- [ ] 8.1 Test: each guard hook run with no writable temp dir and input over 64 KiB denies (escape case 17; passes once #108's fix is in).
- [ ] 8.2 Test: the nine seeded lessons exist, and each names an existing test file.
- [ ] 8.3 Add the proposal rule to `openspec/config.yaml` and the lessons under `examples/team/lessons/`. Rewrite the `docs/team.md` Security model around the boundary statement, the threat model table and the declared crossings. Redraw the diagram.
