## 1. Tests first

- [x] 1.1 `tests/hooks_test.sh`: autonomy-gate, openspec-autonomy and protect-lint-config under `ulimit -f 8`, unwritable `TMPDIR`, input over 64 KiB; protect-lint-config with unreadable edits and non-JSON input
- [x] 1.2 `tests/team_knowledge_test.sh`: team-chief-write-guard with a large write under the same limits
- [x] 1.3 `tests/portability_test.sh`: no `<<<` in the guard hooks; `openspec-autonomy` with no segments makes no decision
- [x] 1.4 Show 1.1 and 1.2 fail on origin/main

## 2. Code

- [x] 2.1 `autonomy-gate.sh`: pipe to python, deny on a non-zero exit
- [x] 2.2 `openspec-autonomy.sh`: no here-strings
- [x] 2.3 `team-chief-write-guard.sh`, `worktree-guard.sh`: no here-strings
- [x] 2.4 `openspec-autonomy.sh`: allow only after at least one segment was checked
- [x] 2.5 `protect-lint-config.sh`: ask when the input or edit text cannot be read

## 3. Docs

- [x] 3.1 changelog.d/fix-48.md
- [x] 3.2 `openspec validate fix-48-hooks-fail-closed --strict`
