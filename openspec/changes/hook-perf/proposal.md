## Why
Every Bash call pays for the guard hooks, and the slowest paid most. `autonomy-gate` took about 100 ms on `git status` (a tokenizer written in bash plus two python starts), 9 s on a 20 KB heredoc and 187 s on a 100 KB one, past the hook timeout. A `git commit -m "$(cat <<'EOF' ... EOF)"` body was never stripped because the `<<` sits inside double quotes, so a commit message mentioning `--no-verify` or `git push origin main` was denied. `block-secrets` and `openspec-autonomy` each cost 40 ms or more on every call. `block-secrets` also existed only in the owner's live hooks directory, unspecified and untested in the repo. The merge-TODO hook in the settings example used `grep -oP`, which BSD grep lacks.

## What Changes
- `autonomy-gate.sh` exits fork-free when the JSON-escaped command cannot trigger any check (no push-guard keyword, `$'`, `claude`, `autonomy-level`, `\u`, `\/`; payload under 20 KB; dial file readable). Otherwise it runs one process, `autonomy_gate.py`: heredoc strip, a Python port of the tamper tokenizer, the dial and the `push-guard.py` verdict. `push-guard.py` gains `verdict()` and a `__main__` guard and keeps its CLI (`--strip`, `--less`) for `gate-self-merge`.
- A heredoc opened inside `$(...)` within double quotes now strips like any other (`git commit -m "$(cat <<'EOF'`). Fake markers in plain quotes, comments, arithmetic and unterminated bodies still do not hide commands.
- `bin/dnw-apply` treats `autonomy_gate.py` as a guard file.
- `openspec-autonomy.sh` reads its input with one `jq`, uses `[[ =~ ]]` and walks up for `.git` in pure bash. Decisions are unchanged.
- New `claude/hooks/block-secrets.sh` (PreToolUse, all input-carrying tools) packages the owner's live hook: one combined `grep -qE`, the per-pattern loop only on a hit, fail closed. Wired in the settings example with `onFailure: block`.
- Settings example: the merge-TODO hook uses a portable `sed -nE` and `if: Bash(gh pr merge:*)`. `tests/portability_test.sh` also scans the settings example for `grep -P`.

Measured p50 old to new: `git status` 100 to 4 ms; commit heredoc 150 to 50 ms; 20 KB body 9 s to 95 ms; 100 KB 187 s to 253 ms; `block-secrets` 45 to 14 ms; `openspec-autonomy` 38 to 10 ms.

## Impact
- Touches guard hooks (`autonomy-gate`, `openspec-autonomy`, `push-guard.py`) and the settings example. Decisions are identical except one deliberate case: a commit whose heredoc body mentions a bypass or a push to main is no longer denied (it is data). Anything the body runs through `$(...)`, backticks or a shell is still checked. After this an agent can no longer be blocked by prose in a commit message, and can do nothing it could not before.
- `block-secrets` is a new deny guard: it can only add denials.
- Specs: `agent-guardrails` (five requirements added), `install-sync` (`autonomy_gate.py` is a guard file).
- Code: `claude/hooks/autonomy-gate.sh`, `autonomy_gate.py`, `push-guard.py`, `openspec-autonomy.sh`, `block-secrets.sh`, `claude/settings.example.json`, `bin/dnw-apply`, `tests/hooks_test.sh`, `tests/block_secrets_test.sh`, `tests/portability_test.sh`, `docs/hooks.md`, `docs/REFERENCE.md`, `docs/scripts.md`.
- An installed machine needs only `dnw-apply` for the hook files (both installers place `claude/hooks/*.py` and `*.sh` through the shared manifest). The user adds the `block-secrets` entry and the new merge-TODO command to `~/.claude/settings.json` by hand; `dnw-doctor` flags both.

## Non-goals
- No change to which commands any guard allows, asks or denies beyond the heredoc case above.
- No new secret patterns and no personal data in patterns.
- No change to `gate-self-merge`, `autonomy-toggle` or the deny rules.
