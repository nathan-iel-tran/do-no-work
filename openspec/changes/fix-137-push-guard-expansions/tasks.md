## 1. Tests
- [x] 1.1 `tests/push_guard_expansions_test.sh`: every bypass form through `autonomy-gate.sh`, plus the unchanged allowed forms
- [x] 1.2 `tests/autonomy_gate_fast_path_test.sh`: one command table through the shell and the Python fast path, which must agree
## 2. Guard
- [x] 2.1 `push-guard.py`: expansion in git and gh subcommand words, unknown working directory, push config keys, send-pack, http-push and subtree push
- [x] 2.2 `autonomy-gate.sh` and `autonomy_gate.py`: matching fast-path pattern
- [x] 2.3 `autonomy-gate.sh`: decode the JSON escapes once before the keyword match; `push-guard.py`: `set -o allexport`, reassignment of an exported name, `declare` and `typeset` export only with `-x`
## 3. Proof
- [x] 3.1 Behaviour diff over a 300+ command corpus and fast-path timing, in the PR Proof
- [x] 3.2 `changelog.d/fix-137.md`
