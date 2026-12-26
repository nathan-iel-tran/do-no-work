## Why
A librarian night that blanks or deletes a lesson, or touches a file outside `lessons/`, exits 1 with the config repo left dirty. Every later night then stops at `config repo dirty`, so one bad night stalls the librarian until the owner cleans the repo by hand. The same exit path already resets the repo when the agent crashes or writes no result.

## What Changes
- A refused night (touched, deleted or blanked paths) restores `lessons/` exactly as a crashed agent does, so a deleted or blanked lesson no longer stalls the next night.
- The reset still names `lessons/` only: a file outside it may be another job's output (the security report), so it is named in the failure and left for the owner.
- `GIT_CONFIG_COUNT` with leading zeros is read as decimal when the engineer environment is built.
- `dnw-doctor` warns when `openssl` or `curl` is missing; the engineer App token needs both.
- `docs/team.md` says the unattended reviewer pass runs on Opus.
- The unarchived feat-48 spec says the minted engineer token replaces an `eng_env` `GH_TOKEN`.
- Test hygiene: a stronger helper-in-environment check, a per-run sleep marker in the bwrap test and a `wait` after a killed decoy.

## Non-goals
- The "stale worktree cannot be removed" failure (D12) is not changed here: `safe-worktree-remove` refuses by design when a stale run left unpushed work.

## Impact
- Touches no guard hook and no deny rule.
- Specs: `software-team` "Librarian" gains a requirement for the clean tree after a refused night.
- Code: `bin/team-librarian`, `bin/team-dispatch`, `bin/dnw-doctor`, tests, `docs/team.md`, `docs/scripts.md`, `changelog.d/fix-99.md`.
