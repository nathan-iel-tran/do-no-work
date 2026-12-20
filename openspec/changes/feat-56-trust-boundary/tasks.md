## How to work this change
- **Plan, independent check, then implement** for every group:
  - Before writing code, the builder writes a short plan in the PR's draft description or a scratch file: files, functions, test cases and a line estimate.
  - A reviewer subagent checks the plan against this change's spec deltas and the design's threat model and declared crossings.
  - Coding starts only after a PASS. A FAIL means revise the plan and re-check.
  - For 5c and 5d the plan is checked against design D1's "Proxy and forwarder detail".
- **Test first** in every group: add the failing escape or unit case, watch it fail on the current code, then change the code.
- **Code style:** Bash 3.2 and BSD tools, `#!/bin/bash`, no comments, small functions.
- **Test setup:** a throwaway `HOME`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR`, with fake `gh` and `claude`. A canary is a file that a planted command would create.
- **Size and order:** each numbered group (or lettered part) is one PR of about 500 changed lines or fewer, tests and docs included. Landing order: 1, 2, 3, 4a, 4b, 4c, 4d, 5a, 5b, 6, 5c, 5d, 5e, 7, 8. Groups 4a to 5e land back to back, with 6 between 5b and 5c. `runner` stays `off` by default until 5d. Nothing is a boundary until 5d.
- **Every group:**
  - a changelog fragment (`scripts/changelog.sh next feat`);
  - `docs/team.md` Security model kept current;
  - `docs/scripts.md`, `docs/config.md` and `docs/REFERENCE.md` when a script or key changes;
  - both installers when a file is added;
  - green runs of `./tests/run-all.sh`, `./scripts/public-safety-check.sh` and `openspec validate --all --strict`.

## 1. Primitives
- [x] 1.1 Tests: `team_read_trusted` resolves the default-branch sha and decodes contents through fake `gh`. An API error fails with no local fallback. A missing file is reported distinctly.
- [x] 1.2 Tests: `team_git_trusted` sets the env and `-c` flags, including `credential.helper=` and `core.askPass=` (asserted through a fake `git`). With real git, it refuses a repo whose local config holds any key outside the allowlist, with `refusing git: unsafe local config <key>`, and no canary runs. Cases: `include.path`, `includeIf.*`, `credential.helper`, `core.askPass`, `url.*.insteadOf`, `http.proxy`, `core.sshCommand`, and a `remote.origin.url` that is not the GitHub URL. Fetch and clone name the GitHub URL on the command line and carry only the command-line `gh auth git-credential` helper (asserted through a fake `git`). It refuses a gitfile `.git`, a symlinked `.git` and a target under `$TEAM_STATE_DIR/runs` (a directory the test creates, since run dirs arrive in group 3; real git). A host-owned scratch clone holding a subdirectory laid out as a bare repo with `core.fsmonitor` is never discovered or used (escape case 12).
- [x] 1.3 Tests: `team_git_seed` clones from a local cache into an empty dir with `protocol.file.allow` scoped to that command. It refuses a non-empty or mounted target. It sets `team_identity` and `remote.origin.url` to the GitHub HTTPS URL, never the cache path.
- [ ] 1.4 Tests: `team_out_copy` refuses a symlink, a FIFO (without opening it, within a timeout), a socket, a directory, a hardlink and an oversized file. It copies a regular file within its cap (escape case 9).
- [x] 1.5 Escape test: the chief-answer input with a moved `origin/HEAD` and a `refs/replace` object still carries GitHub's `CLAUDE.md` (escape cases 6, 7).
- [ ] 1.6 Implement the four helpers in `bin/team-lib.sh`. Switch the chief-answer `CLAUDE.md` read. Add `team_identity` (name and email, both required when set) to the config validator and `docs/config.md`.

## 2. Host-pass settings and reviewer confinement
- [ ] 2.1 Tests: the argv of the chief-answer, librarian and miner passes holds `--setting-sources ""`, a script-written `--settings` and `--agents`. Engineer argv is unchanged in this group.
- [ ] 2.2 Tests: the reviewer gets the host-fetched diff fenced on stdin, with `--tools ""`, an empty scratch cwd and no `--add-dir`. A run-written `.claude/settings.local.json` and `.mcp.json` are not loaded by the reviewer (escape case 18, reviewer half).
- [ ] 2.3 Test: `tests/escape_registry_test.sh` fails on a fixture call site with `--allowedTools "Read Grep Glob"` and no confinement, and on one with no `--tools ""`. It passes on the real `bin/` (escape case 20).
- [ ] 2.4 Implement the flags and a shared `--agents` builder (reusing `team-security`'s). Move the reviewer to stdin.

## 3. Own clone and cache re-seed
- [ ] 3.1 Escape tests (real git): a fake engineer plants `core.fsmonitor`, `core.hooksPath`, `core.sshCommand`, `diff.external`, a `filter` with `.gitattributes`, and `post-checkout` and `reference-transaction` hooks in `/work`. The next tick seeds a second issue in the same repo. No canary runs (escape cases 1 to 4).
- [ ] 3.2 Escape tests: `/work/.git` replaced by a gitfile pointing at the cache, or by a symlink. `objects/info/alternates` naming a host path. The cache is unchanged and no canary runs (escape cases 5, 8).
- [ ] 3.3 Escape tests: `--gc` on a merged PR's run dir with `core.fsmonitor` set deletes it, and no canary runs. A run dir with a mode-000 subdirectory and a symlink to a host file is deleted, and the symlink target is untouched.
- [ ] 3.4 Tests: migration moves every cache and worktree to `quarantine/<date>/` with no git call (a fake `git` records calls and fails on a quarantined path). It re-clones caches from fake GitHub. A `handoff` run is `superseded` and re-run fresh from its approved text. `--gc` drops a 15-day-old quarantine with no git.
- [ ] 3.5 Implement run dirs `runs/<key>/{work,in,out}` with `team_git_seed`, passing `TEAM_IN`, `TEAM_OUT` and `TEAM_WORK` to the engineer. Drop `git worktree add` and `safe-worktree-remove` for runs. Add the migration.

## 4a. Inputs and copy-out
- [ ] 4a.1 Tests: `in/` is created fresh per start and resume, and the run dir has no host-written file outside `in/`. Agent cards and the prompt use `TEAM_IN` and `TEAM_OUT`, never literal `/in` or `/out`.
- [ ] 4a.2 Tests: the `result.json` closed schema holds per status. An extra key, an oversized string and the fence token are each `invalid result file: <reason>` (escape case 11). Until 4c a `pr` status may still carry the legacy `pr` URL, checked by `pr_url_ok`, so engineers that push keep working.
- [ ] 4a.3 Tests: `HANDOFF.md` is required for `handoff` and `question`, and is refused as a symlink, a FIFO or oversized. Its host copy feeds the chief-answer pass and becomes `in/HANDOFF.md` on resume. The earlier `out/HANDOFF.md` is not read again (escape case 9).
- [ ] 4a.4 Implement `/in` writing, the copy-out of the expected names and the schema in `finalize_result`. Add `handback_max_mb` to the config validator and `docs/config.md`.

## 4b. Bundle and host checks
- [ ] 4b.1 Escape tests (real git): a bundle with an extra ref, a tag, `HEAD`, history without the base, an oversized bundle and a corrupt object are each `bundle refused: <reason>`. Fake `gh` and push record no call (escape case 10).
- [ ] 4b.2 Tests: commits adding or modifying `.github/workflows/ci.yml`, `CODEOWNERS`, `.claude/settings.json`, `.gitlab-ci.yml`, `.gitattributes` and `.husky/pre-commit` give `needs-human: change to <path>` with the bundle kept. A rename of `.github/workflows/ci.yml` to `docs/ci.yml`, and a deletion of it, are held the same way. `allow_ci_paths` lets them through (escape case 21).
- [ ] 4b.3 Tests: each of these refuses the push, and the secret is never quoted (escape cases 22, 26):
  - the active Claude token (a fake value) found literally in the patch content of the range;
  - a gitleaks finding (fake `gitleaks`);
  - a bad commit message;
  - a Claude co-author trailer;
  - a foreign author or committer.
- [ ] 4b.4 Implement `team_handback_accept` up to the push decision. Add `allow_ci_paths` to the config validator and `docs/config.md`.

## 4c. Push, PR and posted-text check
- [ ] 4c.1 Tests: a valid hand-back pushes `refs/heads/team/<key>` and no other ref (until 4d adds `team-proof/<key>` for screenshot roles; screenshot roles are `blocked` with `proof upload not available yet` between 4c and 4d), with no force, over the host-set HTTPS remote, with the credential helper at command-line scope and `GIT_CONFIG_GLOBAL=/dev/null`. `gh pr create` gets the neutralised title and body plus `Fixes #<n>`.
- [ ] 4c.2 Tests: the dial file at the push-blocking level, and an unreadable dial file, each block the push and keep the bundle.
- [ ] 4c.3 Tests: a gitleaks-detected string or the active Claude token (a fake value) in the title, the body, `summary`, `reason`, `question` or the chief-answer comment built from `HANDOFF.md` refuses the post with `secret in run text`. The match is never quoted, and the owner gets the revoke-and-reissue DM (escape case 26).
- [ ] 4c.4 Tests: the engineer's script-written settings carry the guard hooks and the push denies read from `claude/settings.example.json`. A drift test fails when the two lists differ.
- [ ] 4c.5 Implement push, PR and the posted-text check. Add the revoke-and-reissue steps (`claude setup-token`) to `docs/team.md`; the `secret in run text` DM links them. Update `eng.md` and the role cards (no push, no `gh` writes, bundle via `$TEAM_OUT`). `DEFAULT_TOOLS` drops the `gh` entries. Remove the legacy `pr` URL from the schema.

## 4d. Screenshot proof upload
- [ ] 4d.1 Tests: PNGs from `out/proof/` are committed to `refs/heads/team-proof/<key>`, which is pushed alongside `team/<key>` (these two refs only), and appear in the host-built Proof. A non-PNG, an oversized file, too many files, a PNG carrying a gitleaks-detected string, and a PNG containing the active Claude token literally are refused (escape cases 25, 26).
- [ ] 4d.2 Implement. Add `proof_max_files` and `proof_max_kb` to the config validator and `docs/config.md`.

## 5a. bwrap runner core
- [ ] 5a.1 Tests: `runner` defaults to `off` (today's path) and `auto`/`bwrap` are opt-in. While the runner is on, a non-`eng` role run ends `blocked` with `role <name> is not on the runner yet`, and `team-mechanic` exits 3 with `mechanic is not on the runner yet`. This refusal is a merge condition for #104 (design, Open PRs): if #104 lands first it carries the refusal, and this test covers it. `auto` needs `bwrap`, `socat`, Node 22.12+, a systemd user scope with `pids` and `memory`, and a passing probe. With the runner on and no backend, the run ends `blocked`, the issue gets `needs-human` with the missing tools named, and nothing is seeded. Each missing piece gives `blocked` with `no isolated runner: <missing>` before seeding. Rootful Docker alone gives `blocked`. On macOS (simulated with `uname`) the result is `no isolated runner: bwrap (Linux only)`. No unsandboxed path remains.
- [ ] 5a.2 Tests on bwrap argv:
  - unshare and die flags, `--cap-drop ALL`;
  - read-only system and `claude` binds, no path under `HOME`;
  - size-capped tmpfs, with `/in` and `/run-config` read-only;
  - hook copies referenced by the settings;
  - `TEAM_IN`, `TEAM_OUT` and `TEAM_WORK` set to the mapped paths.

  The env is exactly the allowlist. The engineer argv holds `--setting-sources ""`, and the settings hold `sandbox.enabled: false`.
- [ ] 5a.2b Tests (bash, `team_config_load`): a role `env` name or an `mcp_servers` `env` name matching `TOKEN`, `KEY`, `SECRET`, `PASSWORD` or `_PAT` (any case) exits 2 with `team: config: roles.<name>: credential-like env name <NAME>`, and a plain name such as `NODE_ENV` loads.
- [ ] 5a.3 Implement `bin/team-run-isolated` (core) and the keys `runner` (default `off`) and `claude_credential`. Add the credential-name refusal for role `env` and `mcp_servers` `env` names; the `mcp_servers` command check waits for group 7. Add the keys to the config validator and `docs/config.md`.
- [ ] 5a.4 Test (fake `claude` records the settings it would load): a run writes `.claude/settings.local.json` with a `Stop` hook and a `.mcp.json`, then is resumed through the runner. The resumed run loads neither, and no canary runs (escape case 18, resume half).

## 5b. Limits, live escapes, doctor
- [ ] 5b.1 Tests: the argv wraps bwrap in `systemd-run --user --scope -p TasksMax -p MemoryMax` and `prlimit --fsize --nofile`, with no `--nproc` or `--as`. An `oom-kill` result maps to `failed: memory limit`, `SIGXFSZ` to `failed: file size limit`, and an oversized run dir to `failed: disk limit`, before copy-out.
- [ ] 5b.2 Live escape tests (`skip (no bwrap)` otherwise; escape cases 13, 14, 16, 19, 23):
  - credential paths are absent;
  - writes to the cache, state dir, `/in` and `/run-config` fail;
  - TIOCSTI fails;
  - a fork bomb is contained while a host command still completes;
  - the memory, file-size and tmpfs limits hold.
- [ ] 5b.3 Add `runner_limits` and `runner_max_disk_mb` to the config validator and `docs/config.md`. `dnw-doctor` names each missing piece and the macOS message. Install `bin/team-run-isolated` from both installers. Docs.

## 5c. Proxy and forwarder programs (runner still off)
- [ ] 5c.0 Spike (run by the owner on the host, outside CI): a real `claude -p` with a plan login, under bwrap with a dummy `CLAUDE_CODE_OAUTH_TOKEN` and `ANTHROPIC_BASE_URL` pointing at this group's real forwarder (its path, header, body and tool checks on), completes one turn, and one request of about 20 MB passes the forwarder. Run the forwarder in its recording mode first and record, in the PR, the paths, query strings, `anthropic-beta` values, body keys and tool types observed. These set `forwarder_betas` and the field allowlist. Then repeat one turn with recording off and all allowlists on. If it fails, record it; 5d then ships with `claude_credential` defaulting to `token`, and the PR says so.
- [ ] 5c.1 Tests (`node:test`): the proxy allows CONNECT 443 to a configured registry only. It refuses other ports and everything in the hard-deny set (`github.com`, `githubusercontent.com`, `ghcr.io` and subdomains; `api.anthropic.com` outside token mode). A private repo, and a repo whose visibility cannot be read, get registries only (escape case 15).
- [ ] 5c.2a Tests (`node:test`), proxy:
  - 405 for non-CONNECT methods;
  - IP literals refused;
  - host normalisation (case, trailing dot, IDNA);
  - hard denies beat a matching allowlist entry, including `codeload.github.com` and `ghcr.io`;
  - a name with any `0.0.0.0/8`, unspecified, NAT64, 6to4, loopback, private, link-local, CGNAT, unique-local, mapped or host-address record refused, with the checked IP dialled (fake resolver);
  - idle timeout and connection cap enforced.
- [ ] 5c.2b Tests (`node:test`), forwarder:
  - exact-path matching: `?beta=true` accepted; any other query, `//`, dot segments and percent-encoding refused;
  - a private-repo run's request with a `web_fetch` tool aimed at an attacker URL is refused (403 `server tool refused`), and so are `web_search`, `code_execution`, any non-custom tool `type`, a top-level `mcp_servers` or `container`, and unknown top-level keys;
  - an `image` or `document` block with `source.type: "url"` in a user message, in `system`, and nested inside a `tool_result` each get 403 `url source refused`; base64 and text sources pass;
  - `anthropic-beta` values outside `forwarder_betas` are dropped;
  - recording mode logs beta values, body keys and tool types but no body or token, still applies the path, header and URL-source checks, and refuses to start when `claude_credential` is set or the runner is on;
  - body cap;
  - duplicate-key body refused;
  - the re-serialised body carries the checked model;
  - only allowlisted headers go upstream;
  - the request count persists across a restart and resets only on a fresh re-run;
  - a body over `forwarder_max_body_mb` gets 413;
  - both programs exit non-zero before listening on a bad config or a missing token;
  - log lines hold no body, header or token.
- [ ] 5c.4 Implement `runner/proxy.mjs` and `runner/forwarder.mjs` (Node 22.12+ standard library only), their `node:test` suites and a `tests/runner_node_test.sh` wrapper. Nothing starts them yet. Each program takes one argument, the path of a JSON run-config file (socket path, allowlist, hard denies, `forwarder_models`, `forwarder_max_requests`, `forwarder_max_body_mb`, `forwarder_betas`, count-file path). It validates that file itself and exits non-zero on a bad one. The plan token arrives only in the forwarder's environment. The tests write these files directly; 5d generates them from the validated team config. Update `openspec/config.yaml`'s Node stack line to "Node: drive/ and the runner's proxy and forwarder only".

## 5d. Runner wiring, default flip, re-quarantine
- [ ] 5d.1 Tests (bash):
  - `team-run-isolated` starts both programs before bwrap with the run's config, binds only their two sockets, and stops them when the scope ends.
  - The run env holds only the dummy token.
  - Sockets are per run and close with the scope. Either socket down gives `runner proxy unavailable`.
  - In token mode the run env holds the plan token, the proxy allows `api.anthropic.com` and nothing more, the owner gets one DM on the mode change and a daily DM while it lasts, each saying the forwarder checks do not apply and linking the revoke-and-reissue steps, and `team-status` shows the mode.
- [ ] 5d.2 Tests (bash, `team_config_load`): an `eng_sandbox_domains` entry matching the hard-deny set (`*.github.com`, `ghcr.io`, `githubusercontent.com`) exits 2 with `team: config: eng_sandbox_domains: <entry> matches a hard deny`.
- [ ] 5d.2a Tests: a denied host name with a fence token, mentions and control characters is cleaned, neutralised and fenced in a blocked comment (escape case 24).
- [ ] 5d.3 Tests: `runner` defaults to `auto`. `runner: off` loads with a deprecation line, host passes (librarian, miner, chief-answer, reviewer, status) run as before, and engineer runs end `blocked` with `runner off is no longer supported`. The first tick re-runs the quarantine and re-seed once (marker version 2), with no git in quarantined dirs.
- [ ] 5d.4 Implement the wiring, the socket lifecycle, the default flip, the second quarantine and the mode DMs. Add `forwarder_models`, `forwarder_max_requests`, `forwarder_max_body_mb`, `forwarder_betas` and `eng_sandbox_domains` (with the hard-deny rejection) to the config validator and `docs/config.md`. Link the token-mode DM to the revoke-and-reissue steps in `docs/team.md` (added in 4c).

## 5e. Prefetch for fix rounds
- [ ] 5e.1 Tests: on a resume after a PR exists, the host writes the PR's check results and review comments (from `gh`, by PR number) into `/in/checks.md` and `/in/comments.md`, fenced, capped and cleaned. Comments from outside `label_actors` are marked untrusted. A `gh` error leaves the run `blocked` rather than resuming without them.
- [ ] 5e.2 Implement.

## 6. Librarian on a copy (lands before 5c and 5d)
- [ ] 6.1 Tests: the librarian runs confined in a scratch copy of `lessons/` with no `.git`. Its settings allow only `Write(./**)` and `Edit(./**)` and deny home, config-dir, state-dir and system paths. A fake `claude` that tries a Write to `$TEAM_CONFIG_DIR/config.json` sees it refused, and the file is unchanged. The config repo is accepted with either an HTTPS or an ssh `remote.origin.url` for the configured repo. With an ssh origin, the librarian's `pull --rebase` and `push` (asserted through a fake `git`) still name `https://github.com/<config repo>.git` on the command line, with only the command-line `gh` credential helper. A planted `.git/config`, a symlink and a file outside `lessons/` are not copied back.
- [ ] 6.2 Implement in `bin/team-librarian`.

## 7. Roles and the mechanic on the runner
- [ ] 7.1 Tests: a role's `skills` are mounted read-only and no other skill is visible. `designer` runs through the runner with its MCP config, and the role block is lifted. An `mcp_servers` command that does not resolve under the read-only binds blocks that role's runs with the reason, and config load still succeeds.
- [ ] 7.2 Tests: the mechanic block is lifted. The mechanic's model-written tests run in the runner on its own clone and it hands back a bundle. Escape cases 1 to 5 run against the mechanic path.
- [ ] 7.3 Implement. Remove `sandboxed()` from `bin/team-mechanic`.

## 8. Threat-model rule, lessons, hook temp files
- [ ] 8.1 Test: each guard hook run with no writable temp dir and input over 64 KiB denies (escape case 17; passes once #108's fix is in).
- [ ] 8.2 Test: the nine seeded lessons exist, and each names an existing test file.
- [ ] 8.3 Add the proposal rule to `openspec/config.yaml` and the lessons under `examples/team/lessons/`. Rewrite the `docs/team.md` Security model around the boundary statement, the threat model table and the declared crossings. Redraw the diagram.
