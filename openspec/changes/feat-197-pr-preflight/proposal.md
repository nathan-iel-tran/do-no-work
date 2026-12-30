## Why

feat-197: the builder pre-push checks (an OpenSpec change folder for a change over 50 code lines, `openspec validate --strict`, a changelog fragment, exec bits, README for new commands) are prose in `claude/agents/implementer.md`, so they are skipped and a reviewer finds them. #303 was BLOCKed on 7941b35 (28 Dec) because it changed behaviour with no OpenSpec change, which cost round 4 and an owner go; #306 was BLOCKed the same day on stale spec deltas. That is the second instance of the class in the daily log of 28 Dec.

## What Changes

- New `bin/pr-preflight [-C DIR] [--base REF]`: runs four checks on the branch against the base (default `origin/main`) and prints one `ok`, `FAIL` or `skip` line per finding plus a summary line; exits 1 when any check fails.
  1. OpenSpec change present when `pr-size`'s code-line count is over 50, or when the diff changes a hook, workflow, agent card, skill, rules file or `claude/settings.example.json` at any size. #303's 7941b35 was 11 code lines in agent cards and a skill, so the line count alone would not have caught it; the path rule is the small-change lane's exclusion (hooks, workflows, guard paths) plus the cards and skills the repo has no spec for yet.
  2. Every touched `openspec/changes/<id>/` passes `openspec validate <id> --strict`; a missing `openspec` binary prints a note and is never silent.
  3. `scripts/changelog.sh check` passes and the diff adds a `changelog.d/<type-N>.md` fragment.
  4. Each new file under `bin/` or `scripts/` is mode 100755 in the index, and each new `bin/` command is named in `README.md`.
- An OpenSpec change means a file the diff adds or changes in a live change folder, or an archive move; deleting a change folder or editing an archived change does not count.
- `README.md` names the command; `docs/REFERENCE.md` and `docs/scripts.md` catalogue it.

## Non-goals

- The PR body Proof check: `pr-push` (feat-195) owns it.
- Wiring the command into `claude/agents/implementer.md`: follow-up once feat-180 and feat-195 land (those files are held by open PRs).

## Impact

- Touches no guard hook and no deny rule.
- Specs: `pr-tooling` (new requirement).
- Code: `bin/pr-preflight`, `tests/pr_preflight_test.sh`, `README.md`, `docs/REFERENCE.md`, `docs/scripts.md`, `changelog.d/feat-197.md`.
