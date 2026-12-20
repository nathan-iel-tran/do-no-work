## Why

fix-48 (#108): `autonomy-gate`, `openspec-autonomy`, `team-chief-write-guard` and `worktree-guard` feed input to their parsers with a here-string. Bash writes a here-string to a temp file (always on bash 3.2, above about 64 KiB on 5.1+). With no writable temp dir the redirection fails: `autonomy-gate` exits 1 with no JSON (a non-blocking exit, so the call goes through), `openspec-autonomy` skips its segment check and answers `allow`, and `team-chief-write-guard` treats the input as not from the chief and lets the write through. fix-45 (#107) closed the same class in four other hooks. `protect-lint-config` also lets an edit through without an ask when jq cannot read the edit text and grep then exits 1.

## What Changes

- `autonomy-gate.sh` pipes the input to `autonomy_gate.py` and answers `deny` when the gate exits non-zero.
- `openspec-autonomy.sh`, `team-chief-write-guard.sh` and `worktree-guard.sh` read through pipes and process substitution, never a here-string.
- `protect-lint-config.sh` answers `ask` when it cannot parse the hook input or the edit text.
- Tests run each hook under `ulimit -f 8` with `TMPDIR` unwritable and input over 64 KiB.

## Impact

- Spec: agent-guardrails (new requirement, no-temp-disk behaviour of the guard hooks).
- `autonomy-gate.sh` and `openspec-autonomy.sh` are contract hooks: `dnw-apply` alerts the owner on change.
