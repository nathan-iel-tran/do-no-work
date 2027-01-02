## Context
`claim_issue` flips labels with one `gh issue edit`; two hosts that both read `ready` both pass it. State (records, worktrees, pids) is per host. GitHub orders issue comments by a rising id, which both hosts read identically.

## Decisions
**D1. Claim comment.** First line `<!-- dnw-claim:v1 host=<16 hex> nonce=<16 hex> -->`, then one visible sentence. Posted with `gh api -X POST repos/<r>/issues/<n>/comments` because the response carries the id; `gh issue comment` returns only a URL. The host keeps `id nonce repo issue` in `$STATE/claims/<key>` before reading back, so a crash after posting leaves a file the next tick releases.

**D2. Who counts.** A comment is a claim only when its author is in `label_actors` (case-insensitive, the rule `gather_answers` uses) and its first line starts `<!-- dnw-claim`. The engineer App never comments for the dispatcher, so no App rule applies. A trusted author's comment that starts the marker but does not match the strict pattern is a malformed claim: the read fails. Anyone else's imitation is ignored without a trace.

**D3. Winner.** Among claims, drop this host's own claims other than the one just posted (a leftover from a crash; deleted in the same step), take `ref` = the newest `updated_at` among the remaining claims, keep those with `ref - updated_at <= claim_stale_minutes * 60`, and pick the lowest id. All hosts compute the same function of the same comment list. Ages use GitHub stamps only. Using claim stamps (not every comment) means a quiet issue with one claim never goes stale on its own, and a late contender's fresh post is what makes an old claim stale.

**D3a. Release marker.** A host that won a claim and whose run ends rewrites its claim comment to `<!-- dnw-claim-released:v1 host=<id> -->` instead of deleting it. A host whose own claim has a released marker by another host with a higher comment id is deposed: someone took over after it and finished, so it must not win back just because the taker's live claim is gone. A claim that never won (a loser, a failed post, a withdrawn read) is deleted, never marked, because a marker would depose a live holder. A host deletes its own older markers when it next takes the issue.

**D4. Take.** Post, write the local file, read back every page, evaluate. Winner: continue to `claim_issue`. Loser: delete the comment, log a skip, return without error. Our own claim missing from the read (author not in `label_actors`): error, withdraw, no start. Any `gh` or parse failure: error, best-effort withdraw, no start.

**D5. Renew.** `claims_tick` runs before `reap_all`. For each record that is `running` (with a pid file), `handoff` or `answered`: read, require that this host's claim exists and wins, then PATCH its body (which moves `updated_at`). Read before write is deliberate: a stale host that refreshed first would push itself ahead of the host that took over. A run with no claim file (feature turned on mid-run) takes one through D4. Read or write errors count an error, leave the run alone and skip finalising it this tick (`CLAIM_UNSURE`).

**D6. Lost.** Not the winner, or deposed (D3a): kill the engineer tree if alive, delete our comment, drop pid and exit files, set status `superseded` with a reason. No label, comment or PR call. The worktree and io dir stay. `team-status` already prints any status and its reason. A later fresh claim on the same issue reuses the worktree like a failed run.

**D7. Release.** `claims_release_ended` runs after `reap_all` and again after `schedule`, so a run that ends while claiming or launching releases in the same tick: a claim file whose record is missing or not `running`/`handoff`/`answered` is marked released if it won, deleted otherwise (404 counts as gone; other errors are counted and the file kept for the next tick). An unreadable record keeps its claim. A key whose renewal could not be checked this tick (`CLAIM_UNSURE`) is neither finalised nor resumed; a live engineer is still timed out. `try_resume` releases when the handoff's issue is closed or no longer `claimed:eng`, so a dead handoff is not renewed forever.

**D8. Config in `team-lib.sh`.** The validator rejects unknown keys, so the two keys must be added to `_TEAM_CFG_DEFAULTS` and `_TEAM_CFG_CHECKS`. That is the only edit to a guard path; all logic lives in `team-dispatch`. `team-authority.sh` is untouched.

## Risks
- A host that sleeps past `claim_stale_minutes` and wakes in the seconds while another host is taking over, before the taker's claim exists, can renew before it sees the takeover, so both briefly believe they hold. GitHub has no compare-and-swap. The next renewal by the host with the higher id sees the other claim live and lower, and stops. The overlap is bounded by one tick, and needs a gap above the stale limit plus an exact collision.
- A suspended engineer that wakes can open a PR before the next tick kills it. The dispatcher cannot prevent that; it only guarantees the dispatcher itself does not finalise or label.
- A `question` releases the claim, so any host may take the issue when it is relabelled `ready`; the question's handoff files are local to the asking host, so another host starts fresh. Reported, not fixed here.

## Calls per tick (feature on)
Idle: 0. Per claimed candidate: POST + one GET per page of comments (+ DELETE when it loses). Per live run each tick: one GET per page + one PATCH. Per run end: one PATCH (a DELETE for a claim that never won). Renewal edits put a fresh random token in the visible line so the edit is never a no-op.
