## Why
On 27 Dec 2026 `/abs/path/to/checkout/scripts/changelog.sh next fix` run from a directory that is not a git repository printed `fix-1` and exited 0, while the same call inside the checkout printed `fix-102`. Agent shells reset their working directory between commands, so an agent calling the script by absolute path reused an ID 101 behind. The script fell back to the caller's directory, found no `CHANGELOG.md` or `changelog.d/`, and counted from zero without saying so.

## What Changes
- Outside a git repository, the script runs from the current directory only when it holds `changelog.d/` or `CHANGELOG.md`. Otherwise `next`, `check` and `compile` exit 1 with a reason on stderr and nothing on stdout.
- Inside a git repository nothing changes. `--help` works from anywhere.
- The script does not guess a repo from its own location: an installed copy would silently read another repo's changelog.

## Impact
- Specs: `changelog-fragments` (Fragment format).
- Code: `scripts/changelog.sh`, `tests/changelog_test.sh`, `changelog.d/fix-103.md`.
