## 1. Tests first

- [x] 1.1 `tests/hooks_test.sh`: autonomy-gate, openspec-autonomy and protect-lint-config under `ulimit -f 8`, unwritable `TMPDIR`, input over 64 KiB; protect-lint-config with unreadable edits and non-JSON input
- [x] 1.2 `tests/team_knowledge_test.sh`: team-chief-write-guard with a large write under the same limits
- [x] 1.3 Show 1.1 and 1.2 fail on origin/main

## 2. Code

- [x] 2.1 `autonomy-gate.sh`: pipe to python, deny on a non-zero exit
- [x] 2.2 `openspec-autonomy.sh`: no here-strings
- [x] 2.3 `team-chief-write-guard.sh`, `worktree-guard.sh`: no here-strings
- [x] 2.4 `protect-lint-config.sh`: ask when the input or edit text cannot be read

## 3. Docs

- [x] 3.1 changelog.d/fix-48.md
- [x] 3.2 `openspec validate fix-48-hooks-fail-closed --strict`
