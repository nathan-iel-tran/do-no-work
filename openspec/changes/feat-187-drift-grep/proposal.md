## Why

feat-187: spec and doc drift is 24% of Opus BLOCKs (17 of 72 sampled). The usual shape: a diff removes a literal from code (a 60 s interval, `JOBS=6`, a three-job layout, a workflow path) and the same literal still stands in a live spec, a pending `openspec/changes/*` delta, `openspec/config.yaml`, `docs/`, README, TODO or CLAUDE.md. A reviewer finds it by reading; a grep over the diff's removed literals finds it for free before the push.

## What Changes

- `bin/drift-grep [--strict] [base]`: reads `git diff` from the merge base with `base` (default `origin/main`) to the working tree, collects the literals the diff removes from code files (numbers with units, bare numbers replaced in the same hunk, `NAME=value` assignments, `--flags`, ENV_NAMES, paths including deleted files), drops each literal that the diff adds back or that still stands in code, and lists every remaining one that still appears in the docs with `file:line`.
- Advisory: exit 0 whatever it finds. `--strict` exits 1 when it lists anything. A bad argument, a directory that is not a git repo or a base that does not resolve exits 2.
- Docs searched: `*.md`, `docs/`, `openspec/` (specs, pending changes, `config.yaml`), so README, TODO, PLAN and CLAUDE.md are covered. Not searched: `CHANGELOG.md`, `changelog.d/`, `openspec/changes/archive/` (history), and files the diff itself adds.

## Non-goals

- A CI gate or a hook: the tool is run by hand or by an agent before the push. Wiring it into the agent cards is a follow-up (the `implementer` card is held by other PRs).
- Literals that are prose ("three jobs"): only the listed classes are extracted.

## Impact

- Touches no guard hook, deny rule or `land.sh`.
- Specs: `pr-tooling` (new requirement).
- Code: `bin/drift-grep`, `tests/drift_grep_test.sh`, `docs/scripts.md`, `docs/REFERENCE.md`, `changelog.d/feat-187.md`.
- Installers: `install.sh` and `install.ps1` place every `bin/*` file by glob, so the script is installed with no edit to either; the `installer` spec's managed set already covers it.
- Installed machines need `dnw-apply` to get `drift-grep` into `~/.local/bin`.
