## Why
- The 27 Dec 2026 merge-grant split keeps T2 `bin/` scripts under the grant, but `land.sh check` (chore-219) still answered OWNER-MERGE for every `bin/` file, for example do-no-work #188 which touches only `bin/ci-wait`.
- A workflow that approves PRs or applies the review label, named `auto-approve.yml`, would count as a plain workflow because the gate-workflow list is name-based.

## What changes
- `bin/**` at the repo root joins the built-in land allowlist. `bin/team-lib.sh`, `bin/team-dispatch`, `bin/repo-bootstrap`, `bin/review-*`, `bin/team-mechanic`, `bin/dnw-apply`, `bin/callrec` and `bin/team-security` become class guard (token handling, ruleset and review rollout, mechanic branch names, the owner alert for guard changes, a stored credential, the sandbox of the security model pass). Gate, guard, review-pass, pr-size, sandbox and token names stay guard or sensitive as before.
- Workflows whose name contains `approv` become class guard.
