## Why
A subagent's prompt cache expires after 5 minutes. A 570 s `ci-wait` under a 600000 ms Bash timeout outlasts it, so each wait that ends rereads the whole conversation uncached. A 270 s wait under a 300000 ms timeout returns inside the window; the implementer already calls it again on `timed out`.

## What
- The implementer waits with `CI_WAIT_TIMEOUT=270` and a Bash `timeout` of 300000, and calls it again on `timed out`.
- `bin/ci-wait` header, the autobuild skill and `docs/scripts.md` name 270 instead of 570.
- The `autobuild-skill` header requirement names `CI_WAIT_TIMEOUT=270`.

## Impact
- Code: `claude/agents/implementer.md`, `bin/ci-wait` (header comment only), `claude/skills/autobuild/SKILL.md`, `docs/scripts.md`, `tests/implementer_agent_test.sh`, `changelog.d/fix-106.md`.
- The default `CI_WAIT_TIMEOUT` of 1200 and the background pattern are unchanged.
