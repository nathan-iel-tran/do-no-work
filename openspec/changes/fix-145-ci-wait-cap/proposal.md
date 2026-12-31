## Why
Foreground `ci-wait` and `gh pr checks --watch` calls that run longer than 270 s make a subagent write its whole context to the prompt cache again after the 5-minute cache expires. In the last 7 days 635 foreground calls ran longer than 270 s, the largest single avoidable cost found. Nearly all of it is wrong instruction text, not a missing cap: the PR-created hook context (injected into every session) and the HOOK-INSTALL snippet tell agents to run `gh pr checks <N> --watch`, which has no timeout at all, and the implementer card names it as the fallback; the `ci-wait` default is 1200 s, so any caller that forgets `CI_WAIT_TIMEOUT=270` blocks for up to 20 minutes.

## What
- Fix the text at its source: the PR-created hook context, the HOOK-INSTALL snippet, the implementer card and the docs say `CI_WAIT_TIMEOUT=270 ci-wait <PR> -R <owner/repo>` and call it again on `timed out`, never `--watch`.
- Cap the foreground wait in `ci-wait`: a `CI_WAIT_TIMEOUT` above 270 s (including the 1200 s default) is lowered to 270 and a stderr line says so and names the background form, `CI_WAIT_BACKGROUND=1 ci-wait <PR>` with `run_in_background`.
- `CI_WAIT_BACKGROUND=1` keeps the long timeout; `0` or unset is the foreground default; any other value exits 2 naming the variable.
- A capped run that is still pending exits 1 with `timed out after 270s`, the existing timeout contract. It never exits 0.
- No script in `bin/` or `claude/skills/` calls `ci-wait` (`land.sh` and `team-*` do not), so none needs the opt-out. The autobuild skill, which waits in the background, sets it.

## Impact
- Code: `bin/ci-wait`, `claude/hooks/post-pr-create.sh`, `tests/ci_wait_test.sh`, `tests/hooks_test.sh`.
- Text: `claude/agents/implementer.md`, `claude/skills/autobuild/SKILL.md`, `claude/skills/tighten/HOOK-INSTALL.md`, `docs/scripts.md`, `docs/hooks.md`.
- Spec: `pr-tooling` "Waiting for CI" and "Foreground wait cap"; `session-hooks` "Review path hint after PR creation". The in-flight deltas in `fix-63-merge-guards`, `docs-12-fleet-merge-grant`, `fix-106-ci-wait-cache-window` and `hook-tuning` are edited to agree.
- Risk: a background caller that does not set `CI_WAIT_BACKGROUND=1` returns after 270 s with `timed out` and has to call again. No merge decision changes.
