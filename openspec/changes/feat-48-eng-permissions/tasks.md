## How to work this change
- Test first for every group: write the failing cases, see them fail, then write the code. Bash 3.2 and BSD tools, `#!/bin/bash`, no `timeout`, `flock`, `mapfile` or GNU-only flags. Functions of 50 lines or fewer, complexity 10 or less, no swallowed errors, no comments. Tests use a throwaway `HOME`, repo, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR` with fake `gh` and `claude` on `PATH`; never the real home, never the network.
- Public repo: placeholders only (`o/app`, `alice`), nothing personal.
- New tests go in new suites. Do not edit `tests/team_dispatch_test.sh` (fix-37 splits it), question code, chief files, `claude/agents/chief*.md` or `tests/run-all.sh`.
- Two stacked PRs. PR 1 is groups 1 to 4 and 7; PR 2 (based on PR 1) is groups 5 to 6 and the last ticks of group 7.

## 1. Parse, validate, derive
Files: `tests/team_checks_parse_test.sh`, `bin/team-lib.sh`.
- [x] 1.1 Tests, schema: valid file, empty object, unknown key, missing `run`, bad names, duplicate name, `comments` name, multi-line and control characters, timeout 0, 3600 and 4000, 12 and 13 checks, 40 and 41 rules, wrong types, not JSON
- [x] 1.2 Tests, rules: accepted `Bash(pnpm:*)`, `Bash(docker compose:*)`, `Bash(bash scripts/check.sh:*)`; rejected `Bash`, `Bash(*)`, `Bash(:*)`, `Bash(bash:*)`, `Bash(rm:*)`, `Bash(curl:*)`, `Bash(gh api:*)`, `Bash(gh:*)`, `Bash(git:*)`, `Bash(git push:*)`, `Bash(git push --force:*)`, `Read(x)`, a rule of 101 characters, `$` and backtick and `;` in a rule
- [x] 1.3 Tests, derivation: `go test ./...`, `golangci-lint run`, `npm run lint`, `pnpm -r test`, `./scripts/check.sh --fast`, `CI=1 go test ./...`, `cd web && npm test | tee out.txt`, `go test $(go list ./...)`, `bash -c "make"`, empty segment
- [x] 1.4 Tests, hard-deny list equals the `Bash(...)` deny entries of `claude/settings.example.json`
- [x] 1.5 Implement `team_checks_parse` and the derivation and overlap functions in `bin/team-lib.sh`

## 2. Read, allowlist, prompt, pre-commit
Files: `tests/team_checks_run_test.sh`, `tests/team_checks_fixture.sh`, `bin/team-dispatch`.
- [x] 2.1 Fixture: fake `gh`, `claude` (records argv and prompt, can write a result and a JSON line), a remote whose default branch holds `.claude/team.json` or not
- [x] 2.2 Tests, allowlist: repo allow plus derived rules in argv once each, custom base list, no team.json equals today's default, never `bypassPermissions`, `--bare`, `--setting-sources`, `--dangerously-skip-permissions`, `--permission-mode auto`; deny list in the settings file unchanged
- [x] 2.3 Tests, source: engineer edit of the worktree file has no effect; a file on a non-default branch is ignored; an unreadable default branch fails the run; invalid files fail with `invalid .claude/team.json:` and a `needs-human` comment; missing file notes `no declared checks`
- [x] 2.4 Tests, pre-commit: installed when the config exists, absent when not, missing binary and failing install fail the run before `claude` starts, `Bash(pre-commit:*)` only with the config
- [x] 2.5 Tests, prompt: declared checks listed as `name: command`, no issue text, resumed runs reread the default branch
- [x] 2.6 Implement the read, store, allowlist, prompt and pre-commit steps in `bin/team-dispatch`

## 3. Denials
Files: `tests/team_checks_run_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`.
- [x] 3.1 Tests, parse: object result, array result, non-JSON lines around it, no field, a second run section only, duplicates, more than 20, long command clipped, Write input never copied, no result line
- [x] 3.2 Tests, comment: blocked and failed runs name the denied commands and suggest `Bash(pnpm test:*)`; `rm -rf` and `gh api` get no suggestion; a rule already allowed is not suggested; a passing run posts nothing
- [x] 3.3 Implement `team_denials_parse`, `team_denials_hint`, the record step in `finalize_run` and the `hand_to_human` paragraph
- [x] 3.4 `tests/team_status_checks_test.sh` and `bin/team-status`: `denied=N` on the run line, up to five `denied` lines, `--json` fields, no `gh` call, plain run unchanged

## 4. Engineer text, examples, docs for PR 1
Files: `tests/team_eng_prompt_test.sh`, `claude/agents/eng.md`, `examples/team/`, `docs/team.md`, `docs/scripts.md`, `docs/config.md`, `changelog.d/feat-48.md`, `TODO.md`, `PLAN.md`.
- [x] 4.1 Tests, `eng.md`: check step, `## Proof`, denied-command `blocked`, `--no-verify`, comment policy and the workaround sentence, body under 120 lines, no new tool
- [x] 4.2 Tests, examples: each `examples/team/repo-*.json` parses through `team_checks_parse` with its checks
- [x] 4.3 Edit `eng.md`; add the three example files; write "Checks and permissions" in `docs/team.md`; update the `team-dispatch` card and the config page
- [x] 4.4 `changelog.d/feat-48.md`, `TODO.md`, `PLAN.md`

## 8. Review fixes: environment and deny rules (PR 1)
Files: `tests/team_env_test.sh`, `tests/team_checks_parse_test.sh`, `tests/team_lib_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`, `examples/team/config.json`, `docs/team.md`, `docs/config.md`.
- [x] 8.1 Tests: `eng_env` config key; `env` list in `.claude/team.json` (valid names, 20 cap, every deny-pattern class refused); engineer environment holds the allowlist and none of the secrets; `eng_env`, `env` and a missing name behave as specified; each new deny rule is in the settings file and cannot be allowed by a repo
- [x] 8.2 Implement `team_env_wanted`, `team_env_collect`, `eng_env_names`, the `env -i` launch, the `env` validation and the six new deny rules
- [x] 8.3 Docs: "Checks and permissions" environment bullet and its honest limit, `eng_env` row, spec, design and proposal

## 10. Review fixes: git config (PR 1)
Files: `tests/team_git_guard_test.sh`, `tests/team_checks_fixture.sh`, `bin/team-dispatch`, `docs/team.md`.
- [x] 10.1 Tests: a planted `core.fsmonitor` is never executed (a planted entry is refused, a leftover baseline file is ignored), each planted key class is refused, a resume with a planted `core.hooksPath` is refused, `git config` and `git -c` are in the deny list and cannot be allowed by a repo
- [x] 10.2 Implement `GIT_HARD`, `GIT_HARD_ENV`, `git_cfg_unlisted`, `git_cfg_check` and the two deny rules
- [x] 10.3 Docs: "Hooks always run" bullet, spec requirement, design section, proposal

## 11. Review fixes: wrappers and deny patterns (PR 1)
Files: `tests/team_checks_parse_test.sh`, `tests/team_env_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`, `docs/team.md`.
- [x] 11.1 Tests: `bash -c`, `sh -c`, `env`, `xargs`, `timeout`, `eval` rules and checks are refused; flags after other arguments match the deny list; a repo cannot allow the new deny rules
- [x] 11.2 Implement the shell and command-runner split in `rule_problem` and the wildcard deny rules
- [x] 11.3 Refuse a wildcard anywhere but one trailing `:*` or ` *` in an allow rule
- [x] 11.4 Read `.claude/team.json` and `.pre-commit-config.yaml` from GitHub at the default branch head sha, fetch that sha by the URL `gh repo view` reports, base worktrees on it, set `GIT_NO_REPLACE_OBJECTS=1`; replace the stored git config baseline with a stateless check; refuse `+` and `-` options after a shell
- [x] 11.3 Docs and spec

## 13. Review fixes: wrappers, deny patterns and baseline (PR 2)
Files: `tests/team_checks_parse_test.sh`, `tests/team_deny_rules_test.sh`, `tests/team_git_guard_test.sh`, `tests/team_checks_fixture.sh`, `tests/team_env_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`, `examples/team/team-json/node.json`, `docs/team.md`.
- [x] 13.1 Tests: every interpreter with a flag, every runner as the first word, `find` with an action or a wildcard, and a wildcard before the end are refused as allow rules and as checks; script paths stay valid
- [x] 13.2 Tests: a model of the documented wildcard matching, with dangerous and ordinary git commands, against the real deny list
- [x] 13.3 Tests: a clone with no baseline is refused when it holds a dangerous entry and recorded when clean; the baseline exists before the engineer starts
- [x] 13.4 Implement the validator rules, the mid-pattern deny rules (docs cited in design.md) and the baseline taken at clone creation
- [x] 13.5 Docs: "Strict" and "Hooks always run" bullets, spec, design, proposal; the node example no longer allows `node:*`

## 14. Structural fixes: allowlist, class-wide deny, branch protection (PR 2)
Files: `tests/team_checks_parse_test.sh`, `tests/team_checks_run_test.sh`, `tests/team_deny_rules_test.sh`, `tests/team_branch_protection_test.sh`, `tests/team_checks_fixture.sh`, `tests/team_env_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`, `examples/team/team-json/*.json`, `docs/team.md`, `TODO.md`.
- [x] 14.1 Tests first: every string from the review (`git -P push origin main`, `--no-pager`, `--no-optional-locks`, `--literal-pathspecs`, `refs/heads/main`, `+refs/heads/main`, `refs/heads/*`, `--mirr`, `--mirro`, `--branches`, `HEAD:heads/main`, `--no-verif`, `--no-veri` on commit, push and merge) is denied, and ordinary commands are not
- [x] 14.2 Replace the option-specific rules with `Bash(git -*)` and the prefix-safe push and `--no-v*` patterns
- [x] 14.3 Tests first: `Bash(bash +x:*)`, `pypy3.10`, `busybox sh`, `deno eval`, `bun -e`, `R -e`, `ipython`, `expect`, `ts-node`, `tsx`, `elixir`, `mksh`, `rbash`, `nu`, `xonsh`, `go test ./... & rm -rf ~` are refused, and the script, runner and `cd` forms that stay valid are accepted
- [x] 14.4 Invert `rule_problem` and the derivation to an allowlist; split checks on `&` too; drop the interpreter and runner blocklists; check that each script path is a regular file on the default branch
- [x] 14.5 Tests first: protected (rulesets, classic, both), unprotected, administrators bypass, API error, bad JSON, resume; implement `team_protection_missing` and `check_default_branch_protected`
- [x] 14.6 Docs, spec, design, proposal; `TODO.md` follow-ups
- [x] 14.7 Review fixes, tests first: a refspec to main or master followed by another word is denied; an unreadable or oversized rules or classic body fails closed (JSON on stdin); push restrictions are not proof; a script path after `cd` is refused; the deny-rule test splits with `tr`; docs say protection is checked at start and resume only

## 5. Proof gate
Files: `tests/team_proof_gate_test.sh`, `bin/team-lib.sh`, `bin/team-dispatch`.
- [x] 5.1 Tests: passing checks recorded with results and a kept log; a failing check comments on the PR with its name and tail and ends `blocked` with `needs-human`; timeout; head mismatch; dirty tracked tree; credentials stripped; no declared checks; no commits skipped; a failed PR comment still ends `blocked`; each declared check runs once; the gate runs once per finalisation
- [x] 5.2 Implement the gate in `finalize_pr`

## 6. Comment check and status
Files: `tests/team_proof_gate_test.sh`, `tests/team_status_checks_test.sh`, `tests/fixtures/fleet-comment-check/`, `bin/team-dispatch`, `bin/team-status`.
- [x] 6.1 Tests, comment check: a narration comment fails; a license header and a suppression with a reason pass; the fetch is cached after the first run and uses the pinned commit; a failed fetch fails the gate; the pin equals the one in `.github/workflows/comment-check.yml`
- [x] 6.2 Tests, status: `checks=<status>` in the count column, plain run unchanged, `--json` fields, no `gh` call
- [x] 6.3 Implement the checker fetch and run, and the status lines

## 9. Review fixes: gate (PR 2)
Files: `tests/team_proof_gate_test.sh`, `tests/team_checks_fixture.sh`, `tests/team_checks_parse_test.sh`, `tests/team_dispatch_test.sh`, `bin/team-dispatch`, `bin/team-lib.sh`, `docs/team.md`, `docs/scripts.md`.
- [x] 9.1 Tests: a check never sees a planted secret and runs under a scratch home with caches passed by name; a `pr` result with no commit, another branch or a fork fails; a 600000-byte and an 80 MB output stay under 270000 bytes on disk with a note; `pre-commit run` over the PR catches a hook the commit skipped; `bwrap` hides the config directories when usable and the record says `none` when not; `pre-commit` and `XDG_*` are refused in `team.json`
- [x] 9.2 Implement `gate_env`, `gate_sandbox`, the capped runner, `run_precommit_check`, the PR head checks and the stricter no-commit rule
- [x] 9.3 `tests/team_dispatch_test.sh`: the fake engineer commits and the fake `gh` serves the checker, because a `pr` result now has to be backed by a commit
- [x] 9.4 Docs: "Checks and permissions" gate, environment and sandbox bullets with the honest limit, spec, design, proposal

## 11. Review fixes: sandbox, claim and pre-commit (PR 2)
Files: `tests/team_gate_sandbox_test.sh`, `tests/team_proof_gate_test.sh`, `tests/team_checks_fixture.sh`, `tests/team_lib_test.sh`, `tests/team_dispatch_test.sh`, `bin/team-dispatch`, `bin/team-lib.sh`, `examples/team/config.json`, `docs/team.md`, `docs/config.md`, `docs/scripts.md`.
- [x] 11.1 Tests: no sandbox fails closed and the PR code never runs; the owner opt-in and its refusal in `team.json`; every credential file and directory hidden, missing paths not listed, `/mnt` on WSL; per-run caches and their removal by `--gc`; the default branch's pre-commit config catches a weakened one; the head and the worktree are compared again after the checks; a planted `core.fsmonitor` is refused and never executed; `allow_unsandboxed_checks` validated
- [x] 11.2 Implement `allow_unsandboxed_checks`, `team_sandbox_probe`, `gate_bwrap`, `gate_sandbox`, per-run caches, `gate_recheck`, the pre-commit config copy and the hardened git calls in the gate
- [x] 11.3 `tests/team_dispatch_test.sh`: the base config opts in to unsandboxed checks, because the fakes cannot sandbox
- [x] 11.4 Docs: sandbox bullet, fail-closed rule, config row, spec requirement and scenarios, design, proposal

## 12. Engineer sandbox and macOS profile (PR 3)
Files: `tests/team_eng_sandbox_test.sh`, `tests/team_gate_seatbelt_test.sh`, `tests/team_checks_fixture.sh`, `tests/team_lib_test.sh`, `tests/team_gate_sandbox_test.sh`, `tests/team_checks_run_test.sh`, `tests/team_dispatch_test.sh`, `bin/team-dispatch`, `bin/team-lib.sh`, `examples/team/config.json`, `docs/team.md`, `docs/config.md`, `docs/scripts.md`.
- [x] 12.1 Tests first: the settings carry the sandbox block, the `Read` denies and the cache variables; owner extensions; WSL `/mnt`; no sandbox fails closed before a worktree exists; the opt-in; macOS; the probe needs `socat`; `eng_sandbox_domains` and `eng_sandbox_allow_read` validated
- [x] 12.2 Implement the engineer sandbox decision, the settings block, per-run caches and the record field
- [x] 12.3 Tests first for the macOS gate profile (`(deny default)`, no `mach-lookup` beyond trustd, exec of `launchctl`/`open`/`osascript` denied, writes only to the real paths of the worktree, scratch home, cache and per-run `TMPDIR`, scratch and worktree `.git` denied, every hidden path denied, missing paths left out, closed without `sandbox-exec`), then `team_seatbelt_profile`, the `Darwin` probe and `gate_seatbelt` (new session, stdin `/dev/null`)
- [x] 12.5 Real-sandbox tests (`tests/team_gate_seatbelt_live_test.sh`, macOS only): `launchctl submit` (also a copy of the binary), `open`, `osascript`, a hard link and a symlink write from outside, writes to `/private/tmp` and the per-user temporary directory, `/dev/tty` and the worktree `.git` all fail, the worktree and per-run `TMPDIR` writes work, and a whole gate run passes
- [x] 12.4 Fixtures: fake `uname`, `sandbox-exec` and `socat`; `FAKE_DROP_SANDBOX` lets the gate see no sandbox after the engineer had one; two assertions in older suites compare the `Bash(...)` deny rules only
- [x] 12.5 Docs, spec, design (Claude Code docs cited)

## 7. Docs, release notes and checks
Files: `docs/team.md`, `docs/scripts.md`, `changelog.d/feat-48.md`, `TODO.md`, `PLAN.md`, this `tasks.md`.
- [x] 7.1 Validate: `openspec validate feat-48-eng-permissions --strict` before code, `openspec validate --all --strict` before each PR
- [ ] 7.2 `./tests/run-all.sh`, shellcheck on the changed scripts, `./scripts/public-safety-check.sh`, fleet comment-check against `origin/main`, `./scripts/changelog.sh check`
- [x] 7.3 PR 2: extend "Checks and permissions" with the gate and the comment check, update the card and the changelog line

## 12. Review fixes: local git config allowlist (PR 1)

- [x] 12.1 Tests: planted alternates with `core.alternateRefsCommand` never runs the command, alternates alone, grafts, an include and an unlisted `core` key fail the run, a tag named like the branch, a failing `.pre-commit-config.yaml` read, a fetch that does not bring the sha
- [x] 12.2 `git_cfg_check` becomes an allowlist plus the alternates and grafts checks; `core.alternateRefsCommand=` in `GIT_HARD`; `GIT_TERMINAL_PROMPT=0`; head lookup by `commits/heads/<branch>`
- [x] 12.3 Docs: raw media type, `gh auth setup-git`, allowlist

## 13. Review fixes: gc and the fetch window (PR 1)

- [x] 13.1 Tests: gc with a planted clean filter runs nothing and leaves the worktree, a config planted between the check and the fetch fails the run
- [x] 13.2 `git_cfg_check` before gc, before the fetch and before `worktree add`; askpass programs that fail; `protocol.file.allow=never` on the fetch
- [x] 13.3 Docs and spec state the remaining race, closed by `feat-56` group 3

## 14. Review fixes: sandbox namespaces, writable paths, git pointer (PR 2)

- [x] 14.1 Tests: real `bwrap` (skipped without one) shows no dispatcher `environ` in `/proc`, kills a `setsid` child, hides host `/tmp` sockets and `/run/user`, leaves only `home` and `tmp` in the scratch, and runs git through `GIT_DIR`; fake-`bwrap` pins `--unshare-pid`, `--unshare-ipc`, the tmpfs mounts, no writable host temp directory and probe equals call; a check that rewrites `.git` (file, directory, symlink) blocks the gate; a strict-config macOS case blocks with `no sandbox` and no PR code
- [x] 14.2 `team_bwrap_argv` shared by `team_sandbox_probe` and `gate_bwrap`, per-run `$SCRATCH/tmp`, `GIT_DIR`/`GIT_WORK_TREE` for the checks, `gate_git`, `gate_find_gitdir`, `gate_pointer_ok` before, after and in the recheck
- [x] 14.3 Docs: team.md sandbox bullet, spec scenarios, design section

## 15. Review fixes: pin scope, state under /tmp, hidden files (PR 2)

- [x] 15.1 Tests: a declared check that runs `git init` and commits in `$TMPDIR` passes under real `bwrap` and sees no `GIT_DIR`; pre-commit gets the pin; a state directory under `/tmp` keeps the gate working under real `bwrap`; `~/.Xauthority` is hidden; the real-`bwrap` suite builds its directories under the git-ignored `.test-tmp/` of the checkout, never the real home
- [x] 15.2 `run_pinned_check` for pre-commit and comments only, `--ro-bind "$STATE"` after the tmpfs mounts in `team_bwrap_argv`, `.Xauthority` in `TEAM_HIDE_FILES`
- [x] 15.3 Docs: loopback TCP and abstract unix sockets stay reachable, spec, design

## 16. Review fixes: sockets, symlinks, Read rules, session kill, trustd (PR 92)

- [x] 16.1 Tests first, then `(deny network-outbound (remote unix-socket))` with only mDNSResponder allowed back; live case connects to a unix socket outside the writable trees and fails; docs corrected
- [x] 16.2 Tests first (unit, profile and live) for a symlinked hidden file, then `team_resolve_link` (hop limit, loop fails closed) and denial of link and target
- [x] 16.3 Tests first, then per-child `Read` deny rules for `~/.config` and `~/.claude` minus `gh`, `git` and the owner grants; the test that locked in the gap is replaced
- [x] 16.4 Tests first (double fork, timeout), then `run_bounded` runs in its own session and kills the process group; the limit for a child that calls `setsid` is documented
- [x] 16.6 Review round 2: symlinks inside hidden directories are walked and their targets denied; unix sockets allowed inside the writable trees; `cd -P` in `team_realpath`; `perl` added to the `dnw-doctor` tool check and the docs; two vacuous tests tightened
- [x] 16.7 Review round 3: the symlink walk fails closed when `find` cannot list a hidden directory (list goes to a scratch file, `find` status checked); tests for directory links, a link cycle, an unlistable directory, symlinks to the outside socket in the writable trees (live), and a behaviour test for `perl` in `dnw-doctor`
- [x] 16.5 Verified live on the Mini that Go TLS fails without trustd; `mach-lookup` limited to `com.apple.trustd` and `com.apple.trustd.agent`; live network-fetch cases (curl, git, Go)
