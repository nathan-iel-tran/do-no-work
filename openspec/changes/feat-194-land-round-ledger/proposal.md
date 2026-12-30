## Why
- The cap of 3 review rounds per change is prose counted in one builder's memory. team-watch #89 reached 6 BLOCK verdicts, spending-app #328 reached 5 and do-no-work #270 reached 4. Ten changes were reopened as a new PR in 14 days, which resets any per-PR count.

## What changes
- `land.sh check` reads a ledger of BLOCK verdicts from the verdicts directory (`$LAND_VERDICTS_DIR`, default `$HOME/.claude/verdicts`) and counts them per change, not per PR. A verdict file is `<repo-name>-<pr>-<sha7>.md`; its last `VERDICT:` line decides whether it is a BLOCK. Another PR of the same repo belongs to the same change when its title id (`[type-N]` or `[TICKET]`), its branch name or its branch id prefix equals the current PR's, or when it was created before the current PR, within 14 days of it, and shares more than half of the files of the smaller of the two PRs. A renamed change id therefore does not reset the count.
- With a `--verdict` file and 3 or more BLOCKs in the ledger, `check` answers `REFUSED: review cap reached (3 BLOCKs: <files>); owner go needed` (exit 1). The owner overrides with `LAND_CAP_OVERRIDE=<change-id>` in the environment of the check; no file read by `check` can set it.
- With 1 or more earlier BLOCKs, the verdict must carry at least one `Prior: <id> fixed|open|disputed` line per earlier BLOCK verdict, else `check` refuses.
- Head, scope and PASS checks are unchanged. A first round and a PASS-only history are unaffected.
