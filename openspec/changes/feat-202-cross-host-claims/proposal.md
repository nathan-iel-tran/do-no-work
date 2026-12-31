## Why
- feat-202. The unattended team claims an issue per host: the dispatcher flips `ready` to `claimed:eng` with one `gh issue edit`, and its run records, worktrees and pid files are local. Two hosts on one GitHub account can both read `ready` and both start an engineer; `docs/team.md` ("Move to another host") tells the owner never to run two. The owner asked on 31 Dec 2026 to run the team on two machines at once.
- GitHub gives every issue comment a higher id than the one before it. That is a total order both hosts see identically, so a claim comment can decide a race with no lock service and no new permission.

## What Changes
- **Opt-in claims.** Config `cross_host_claims` (default `false`) and `claim_stale_minutes` (default 45). With the key off, the dispatcher makes the same GitHub calls as before and writes no extra file.
- **Host id.** A random 16 hex digit id in `$TEAM_STATE_DIR/host-id`, created once. Never a hostname, user name or path.
- **Claim protocol.** To take a `ready` issue the host posts a comment whose first line is a hidden marker with its host id and a per-claim nonce, reads every comment back (all pages), and counts only claims by `label_actors`. The lowest comment id among live claims wins. Only the winner edits labels and starts an engineer; a loser deletes its comment and moves on in the same tick.
- **Renewal and staleness.** Each tick the host renews the claim of every live, handed-off or answered run by editing its comment. Ages come from GitHub's `updated_at` stamps, never the local clock: a claim is stale when it trails the newest claim stamp on the issue by more than `claim_stale_minutes`.
- **Waking host.** Before renewing, resuming or finalising a run, the host re-reads and checks it still holds the claim. If not, it kills the engineer if alive, marks the record `superseded`, keeps the worktree, and touches no label or PR. `team-status` shows the record as it shows any status.
- **Release.** A run that ends as `pr`, `failed`, `blocked`, `question` or `superseded`, or a handoff that is closed or no longer `claimed:eng`, releases its claim: the comment is rewritten to a release marker, which stops an older host that wakes from winning the issue back.
- **Fail closed.** Any `gh` error, unreadable page or malformed claim by a trusted author means the issue is not started this tick and the error is counted.
- **Docs.** `docs/team.md` replaces the "do not run two hosts" warning with the steps to turn this on; `docs/config.md` and the reference page list the keys.

## Non-goals
- No new label, credential, token scope or GitHub permission. The calls are `gh api` POST, PATCH and DELETE on the host's own issue comments, within the access `gh issue comment` already needs.
- No change to which issues are eligible, to `label_actors`, or to the engineer.
- No attempt to stop a suspended engineer that wakes and acts before the next tick; the next tick kills it (design, Risks).

## Impact
- `bin/team-dispatch`: claim functions and four call sites (`launch_new`, `try_resume`, `reap_one`, `main`).
- `bin/team-lib.sh` (a guard path): two config keys in the defaults and checks only. The config validator rejects unknown keys, so a key cannot be added anywhere else.
- Tests: `tests/team_claims_test.sh` (two fake hosts, one shared fake `gh`).
- Docs: `docs/team.md`, `docs/config.md`, `docs/scripts.md`, `examples/team/config.json`, `changelog.d/feat-202.md`.
- Likely conflicts: PR #323 (end-to-end suites) adds `tests/e2e_*` and shares `tests/team_dispatch_fixture.sh`, which this change does not edit; PR #270 edits `bin/team-dispatch` near the same call sites (`launch_new`, `try_resume`, `main`) and will need a hand merge.
