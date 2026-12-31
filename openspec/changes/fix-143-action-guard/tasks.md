## 1. Tests first

- [x] 1.1 `tests/action_guard_gh_test.sh`: pass-through fidelity (arguments, stdin, exit code, signal, terminal), inactive outside a session, two wrapper copies, no real `gh`; merges through `sh -c`, `xargs`, `env`, a pipe into a shell, a gh alias and a gh shell alias; `gh pr merge` flag forms; the pin, label, checks and dial; the routing red and its parity with `land.sh`; `gh api` REST and GraphQL merges from arguments, a file and stdin; overhead over 25 runs
- [x] 1.2 `tests/action_guard_push_test.sh`: real temporary repositories pushing to local bare remotes: `main` and `master` update and delete refused, other branches and their force pushes allowed, the direct-main list (fast-forward allowed, rewrite and delete refused, URL forms), dial `less`, outside a session, chained hook arguments, stdin and exit code
- [x] 1.3 `tests/action_guard_install_test.sh`: link and copy placement, rc line once, enrol, enrol twice, an existing hook chained, a hooks path inside the work tree, un-enrol restores, remove and the opt-out marker

## 2. Code

- [x] 2.1 `guard/gh`
- [x] 2.2 `guard/pre-push`
- [x] 2.3 `install.sh`: placement, rc line, `--guard-repos`, `--unguard-repos`, `--remove-action-guard`
- [x] 2.4 Mutate each new branch once and confirm a test fails
- [x] 2.5 After review: one accepted `gh pr merge` form and command position instead of an imitation of gh's parser; aliases refused unless shown harmless; `mergeBranch`; a red run replaced only by a newer `success`; rc file without a final newline; stdin copy failure, cleanup and binary bodies; branch-merge route only on a write
- [x] 2.6 Action guard tests pass `--no-deps` on every `install.sh` call and fail if a package manager stand-in is called; `install.sh` pins `@fission-ai/openspec` to 1.7.0
- [x] 2.7 Mutate again, in an environment with a throwaway `HOME` and stand-ins for every package manager
- [x] 2.8 After the second full review: every `gh api` argument with a `/` is checked on a write; `--remove-action-guard` exits 1 and cleans up when an rc file cannot be rewritten
- [x] 2.9 After the third full review: the `gh api` search is replaced by one accepted write form built from this repository's own calls (no decoding, no body read, GraphQL queries only); `--remove-action-guard` keeps a copy of the rc file and puts it back when the write fails
- [x] 2.10 After the fourth full review: the pre-push hook reads each ref line from its end and refuses a line it cannot read; a method-override header is refused on any `gh api` call; the rc rewrite's temporary files are private

## 3. Docs

- [x] 3.1 `docs/hooks.md` card with the limits, `docs/REFERENCE.md` row, `docs/install.md` install map row, `docs/scripts.md` installer flags, `README.md` guardrails line, `changelog.d/fix-143.md`

## 4. Follow-ups (not in this change; each needs its own card)

- [ ] 4.1 `bin/dnw-doctor`: warn when `gh` in a session shell is not the wrapper, and when the current repository is not enrolled
- [ ] 4.2 `claude/skills/land/land.sh`: a subcommand for the routing-only check, so the wrapper calls it instead of carrying a copy
- [ ] 4.3 `docs/diagrams/install*` and `guardrails*`: add the action guard (needs the diagram-design plugin)
- [ ] 4.4 A session hook that enrols the session's repository, so a new clone is covered without rerunning the installer
- [ ] 4.5 `claude/skills/autobuild/SKILL.md`: its merge line has no `--match-head-commit`, which the wrapper refuses; change it to the accepted form
- [ ] 4.6 `tests/portability_test.sh`: add `guard/*` to the files its bash 3.2 and BSD checks scan
- [ ] 4.7 `installer` spec: the `Placement mode` managed set does not list `guard/`
